#!/usr/bin/env bash
# Live lookups for the newest Helm chart, container image tag, or GitHub release.
# Every result carries its source and a UTC timestamp. Nothing here reads a cache
# that could be stale, and nothing edits files or touches a cluster.
# Needs: helm, jq, curl. gh is needed for `release`. Works on bash 3.2.

set -uo pipefail

readonly DEFAULT_FILTER='^v?[0-9]+\.[0-9]+\.[0-9]+$'
readonly MAX_PAGES="${LATEST_MAX_PAGES:-30}"
readonly ACCEPT_MANIFEST='application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json'

REG_TOKEN=""
REG_REPO=""
REG_HDR=""
HUB_BODY=""
TAGS_FILE=""
TRUNCATED=0
TRUNC_NOTE=""

usage() {
  cat <<'EOF'
Usage:
  latest.sh chart   <repo/chart | oci://host/path/chart | chart --repo URL> [--versions N]
  latest.sh images  <repo/chart | oci://...> [--version V] [-f values.yaml] [--set k=v]
  latest.sh image   <[registry/]repo[:tag]> [--filter REGEX] [--top N]
  latest.sh release <owner/repo> [--top N]

chart    newest stable chart version, its appVersion and kubeVersion, from a freshly fetched index
images   every container image a chart version deploys (helm template); this is the real "pod version"
image    newest stable tag from the registry API, with digest. Default filter: x.y.z or vX.Y.Z only
release  newest GitHub releases with prerelease flags and dates

Env: LATEST_MAX_PAGES caps registry pagination (default 30).
EOF
}

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
die() { echo "error: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is required but not installed"; }

# Sort x.y.z tags by numeric parts (BSD sort has no reliable -V). Highest last.
semver_sort() {
  awk '{
    t = $0; sub(/^v/, "", t); split(t, a, ".")
    printf "%09d%09d%09d\t%s\n", a[1], a[2], a[3], $0
  }' | sort -s -k1,1 | cut -f2-
}

# ---- registry plumbing ------------------------------------------------------

split_image() {
  local ref="$1" last first
  ref="${ref%%@*}"
  last="${ref##*/}"
  [[ "${last}" == *:* ]] && ref="${ref%:*}"
  first="${ref%%/*}"
  if [[ "${ref}" == */* && ( "${first}" == *.* || "${first}" == *:* || "${first}" == localhost ) ]]; then
    IMG_HOST="${first}"; IMG_REPO="${ref#*/}"
  else
    IMG_HOST="docker.io"; IMG_REPO="${ref}"
    [[ "${ref}" != */* ]] && IMG_REPO="library/${ref}"
  fi
  IMG_API_HOST="${IMG_HOST}"
  [[ "${IMG_HOST}" == "docker.io" ]] && IMG_API_HOST="registry-1.docker.io"
}

# Answer a Bearer challenge from the last response headers. Works for Docker Hub,
# ghcr.io, quay.io and public.ecr.aws without hardcoding any of them.
reg_token() {
  local challenge realm service
  challenge="$(grep -i '^www-authenticate:' "${REG_HDR}" | tail -1 | tr -d '\r')"
  realm="$(printf '%s' "${challenge}" | sed -n 's/.*realm="\([^"]*\)".*/\1/p')"
  service="$(printf '%s' "${challenge}" | sed -n 's/.*service="\([^"]*\)".*/\1/p')"
  [[ -n "${realm}" ]] || return 1
  curl -fsS --max-time 20 "${realm}?service=${service}&scope=repository:${REG_REPO}:pull" \
    | jq -r '.token // .access_token // empty'
}

# GET with one automatic auth retry. Body on stdout, headers in REG_HDR.
reg_get() {
  local url="$1" body retried=0
  shift
  while :; do
    if [[ -n "${REG_TOKEN}" ]]; then
      body="$(curl -sSL --max-time 30 -D "${REG_HDR}" -H "Authorization: Bearer ${REG_TOKEN}" "$@" "${url}")" || return 1
    else
      body="$(curl -sSL --max-time 30 -D "${REG_HDR}" "$@" "${url}")" || return 1
    fi
    if grep -qE '^HTTP/[0-9.]+ 401' "${REG_HDR}" && [[ "${retried}" -eq 0 ]]; then
      retried=1
      REG_TOKEN="$(reg_token)" || return 1
      continue
    fi
    printf '%s' "${body}"
    return 0
  done
}

# Docker Hub lists v2 tags alphabetically, so a capped walk can miss the newest.
# Its own API orders by push time, which is what we want. Anonymous callers are
# cut off after 10 pages (the 1000 most recently pushed tags) with a 403.
# Runs in the current shell (not $(...)) so TRUNCATED reaches the report.
hub_tags() {
  local url="https://hub.docker.com/v2/repositories/${IMG_REPO}/tags?page_size=100&ordering=last_updated" page=0 body code
  while [[ -n "${url}" && "${page}" -lt "${MAX_PAGES}" ]]; do
    code="$(curl -sS --max-time 30 -o "${HUB_BODY}" -w '%{http_code}' "${url}")" || return 1
    if [[ "${code}" == 403 && "${page}" -gt 0 ]] && grep -q 'pagination offset' "${HUB_BODY}"; then
      TRUNCATED=1; TRUNC_NOTE="Docker Hub anonymous cap: newest 1000 pushed tags scanned"
      return 0
    fi
    [[ "${code}" == 200 ]] || { echo "error: Docker Hub returned ${code}: $(head -c 200 "${HUB_BODY}")" >&2; return 1; }
    jq -r '.results[].name' "${HUB_BODY}"
    url="$(jq -r '.next // empty' "${HUB_BODY}")"
    page=$((page + 1))
  done
  if [[ -n "${url}" ]]; then TRUNCATED=1; TRUNC_NOTE="stopped at LATEST_MAX_PAGES=${MAX_PAGES}"; fi
  return 0
}

registry_tags() {
  local url="https://${IMG_API_HOST}/v2/${IMG_REPO}/tags/list?n=1000" page=0 body next
  while [[ -n "${url}" && "${page}" -lt "${MAX_PAGES}" ]]; do
    body="$(reg_get "${url}")" || return 1
    if ! printf '%s' "${body}" | jq -e '.tags' >/dev/null 2>&1; then
      echo "error: no tag list from ${url} ($(head -1 "${REG_HDR}" | tr -d '\r'))" >&2
      return 1
    fi
    printf '%s' "${body}" | jq -r '.tags[]?'
    next="$(sed -n 's/^[Ll]ink: <\([^>]*\)>; rel="next".*/\1/p' "${REG_HDR}" | tr -d '\r')"
    [[ -z "${next}" ]] && return 0
    url="https://${IMG_API_HOST}${next}"
    page=$((page + 1))
  done
  TRUNCATED=1; TRUNC_NOTE="stopped at LATEST_MAX_PAGES=${MAX_PAGES}; tag list is alphabetical so the newest may be missing"
}

image_digest() {
  reg_get "https://${IMG_API_HOST}/v2/${IMG_REPO}/manifests/$1" -I -H "Accept: ${ACCEPT_MANIFEST}" >/dev/null 2>&1
  grep -i '^docker-content-digest:' "${REG_HDR}" | tr -d '\r' | awk '{print $2}'
}

# ---- subcommands ------------------------------------------------------------

cmd_image() {
  local ref="" filter="${DEFAULT_FILTER}" top=5 tags matched latest digest
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --filter) filter="$2"; shift ;;
      --top) top="$2"; shift ;;
      *) ref="$1" ;;
    esac
    shift
  done
  [[ -n "${ref}" ]] || die "image reference required"
  need curl; need jq

  TRUNCATED=0; TRUNC_NOTE=""
  split_image "${ref}"
  REG_REPO="${IMG_REPO}"

  if [[ "${IMG_HOST}" == "docker.io" ]]; then
    hub_tags > "${TAGS_FILE}" || die "Docker Hub tag lookup failed for ${IMG_REPO}"
  else
    registry_tags > "${TAGS_FILE}" || die "registry tag lookup failed for ${IMG_HOST}/${IMG_REPO}"
  fi
  tags="$(cat "${TAGS_FILE}")"

  matched="$(printf '%s\n' "${tags}" | grep -E "${filter}" | sort -u | semver_sort)"
  [[ -n "${matched}" ]] || die "no tags matched ${filter} (scanned $(printf '%s\n' "${tags}" | wc -l | tr -d ' ') tags)"
  latest="$(printf '%s\n' "${matched}" | tail -1)"
  digest="$(image_digest "${latest}")"

  echo "image:             ${IMG_HOST}/${IMG_REPO}"
  echo "latest_tag:        ${latest}"
  echo "digest:            ${digest:-unavailable}"
  echo "newest_${top}:        $(printf '%s\n' "${matched}" | tail -"${top}" | tr '\n' ' ')"
  echo "filter:            ${filter}"
  echo "tags_scanned:      $(printf '%s\n' "${tags}" | wc -l | tr -d ' ') (truncated: $([[ "${TRUNCATED}" -eq 1 ]] && echo "YES - ${TRUNC_NOTE}" || echo no))"
  echo "source:            registry API ${IMG_API_HOST}$([[ "${IMG_HOST}" == docker.io ]] && echo ' + hub.docker.com tag order')"
  echo "checked_at:        $(now_utc)"
}

cmd_chart() {
  local ref="" repo_url="" versions=5 repo_name="" meta list chart_ver app_ver kube_ver source_line
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --repo) repo_url="$2"; shift ;;
      --versions) versions="$2"; shift ;;
      *) ref="$1" ;;
    esac
    shift
  done
  [[ -n "${ref}" ]] || die "chart reference required"
  need helm; need jq

  if [[ "${ref}" == oci://* ]]; then
    meta="$(helm show chart "${ref}" 2>&1)" || die "helm show chart failed: ${meta}"
    list="$(oci_chart_versions "${ref}")"
    source_line="OCI registry ${ref}"
  elif [[ -n "${repo_url}" ]]; then
    meta="$(helm show chart "${ref}" --repo "${repo_url}" 2>&1)" || die "helm show chart failed: ${meta}"
    list=""
    source_line="${repo_url} (index fetched fresh)"
  else
    repo_name="${ref%%/*}"
    helm repo list 2>/dev/null | awk 'NR>1{print $1}' | grep -qx "${repo_name}" \
      || die "helm repo '${repo_name}' is not configured; use: chart <name> --repo URL"
    helm repo update "${repo_name}" >/dev/null 2>&1 || echo "warning: helm repo update ${repo_name} failed; index may be stale" >&2
    meta="$(helm show chart "${ref}" 2>&1)" || die "helm show chart failed: ${meta}"
    list="$(helm search repo "${ref}" --versions -o json | jq -r --argjson n "${versions}" '.[0:$n][] | "\(.version) (app \(.app_version))"')"
    source_line="$(helm repo list | awk -v r="${repo_name}" '$1==r{print $2}') (helm repo update ${repo_name})"
  fi

  chart_ver="$(printf '%s\n' "${meta}" | awk '/^version:/{print $2}')"
  app_ver="$(printf '%s\n' "${meta}" | awk -F': *' '/^appVersion:/{gsub(/"/,"",$2); print $2}')"
  kube_ver="$(printf '%s\n' "${meta}" | awk -F': *' '/^kubeVersion:/{print $2}')"

  echo "chart:             ${ref}"
  echo "latest_chart_ver:  ${chart_ver}"
  echo "app_version:       ${app_ver:-not declared}"
  echo "kube_version:      ${kube_ver:-not declared}"
  [[ -n "${list}" ]] && echo "newest_${versions}:        $(printf '%s\n' "${list}" | tr '\n' ';')"
  echo "source:            ${source_line}"
  echo "checked_at:        $(now_utc)"
  [[ "${chart_ver#v}" != "${app_ver#v}" ]] \
    && echo "note:              chart version differs from appVersion; the pod image comes from values, see: latest.sh images ${ref}"
  return 0
}

oci_chart_versions() {
  local ref="${1#oci://}"
  TRUNCATED=0
  split_image "${ref}"
  REG_REPO="${IMG_REPO}"
  registry_tags | grep -E "${DEFAULT_FILTER}" | sort -u | semver_sort | tail -"${versions}"
}

cmd_images() {
  local ref="" version="" args=() rendered name
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version) version="$2"; shift ;;
      -f | --set) args+=("$1" "$2"); shift ;;
      *) ref="$1" ;;
    esac
    shift
  done
  [[ -n "${ref}" ]] || die "chart reference required"
  need helm

  [[ "${ref}" != oci://* ]] && helm repo update "${ref%%/*}" >/dev/null 2>&1
  name="$(basename "${ref}")"
  rendered="$(helm template "${name}" "${ref}" ${version:+--version "${version}"} ${args[@]+"${args[@]}"} 2>&1)" \
    || die "helm template failed (chart may need required values; pass -f or --set): $(printf '%s' "${rendered}" | tail -3)"

  echo "chart:             ${ref}"
  echo "chart_version:     $(helm show chart "${ref}" ${version:+--version "${version}"} 2>/dev/null | awk '/^version:/{print $2}')${version:+ (pinned)}"
  echo "images:"
  printf '%s\n' "${rendered}" \
    | grep -E '^[[:space:]]*-?[[:space:]]*image:[[:space:]]*' \
    | sed -E 's/^[[:space:]]*-?[[:space:]]*image:[[:space:]]*//; s/["'"'"']//g' | sort -u | sed 's/^/  - /'
  echo "source:            helm template (rendered with chart defaults${args:+ plus overrides})"
  echo "checked_at:        $(now_utc)"
  echo "note:              images set only through CRDs, operators, or init jobs may not appear in rendered manifests"
}

cmd_release() {
  local repo="" top=5
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --top) top="$2"; shift ;;
      *) repo="$1" ;;
    esac
    shift
  done
  [[ -n "${repo}" ]] || die "owner/repo required"
  need gh; need jq

  echo "repo:              ${repo}"
  echo "latest_release:    $(gh api "repos/${repo}/releases/latest" --jq '"\(.tag_name)  published \(.published_at)"' 2>/dev/null || echo 'none flagged latest')"
  echo "recent:"
  gh api "repos/${repo}/releases?per_page=${top}" \
    --jq '.[] | "  - \(.tag_name)  \(.published_at)  \(if .prerelease then "PRERELEASE" elif .draft then "DRAFT" else "stable" end)"'
  echo "source:            GitHub API repos/${repo}/releases"
  echo "checked_at:        $(now_utc)"
  echo "note:              'latest' is the newest non-prerelease by date; a backport can outrank a higher version"
}

main() {
  local cmd="${1:-}"
  [[ -n "${cmd}" ]] || { usage; exit 1; }
  shift
  REG_HDR="$(mktemp)"; HUB_BODY="$(mktemp)"; TAGS_FILE="$(mktemp)"
  trap 'rm -f "${REG_HDR}" "${HUB_BODY}" "${TAGS_FILE}"' EXIT
  case "${cmd}" in
    chart) cmd_chart "$@" ;;
    images) cmd_images "$@" ;;
    image) cmd_image "$@" ;;
    release) cmd_release "$@" ;;
    -h | --help | help) usage ;;
    *) usage; exit 1 ;;
  esac
}

main "$@"
