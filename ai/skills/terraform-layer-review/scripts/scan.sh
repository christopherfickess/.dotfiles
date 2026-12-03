#!/usr/bin/env bash
# Mechanical Terraform convention scan. Report only: this script never edits files.
# Output is tab-separated: LEVEL  path:line  rule  message
# Portable to bash 3.2 and BSD awk/grep so it runs unchanged on macOS, Linux and WSL.

set -uo pipefail

readonly TAB=$'\t'
readonly SKIP_DIRS='/\.terraform/|/\.git/|/\.terragrunt-cache/|/examples?/|/tests?/'
readonly ID_PATTERN='"(vpc|subnet|sg|rtb|igw|nat|eni|tgw|tgw-attach|vpce|ami|vol|i)-[0-9a-f]{8,17}"|arn:aws[a-z-]*:[a-z0-9-]*:[a-z0-9-]*:[0-9]{12}:|(account_id|account)[[:space:]]*=[[:space:]]*"[0-9]{12}"'
readonly REGION_PATTERN='"(us|eu|ap|ca|sa|me|af)-(east|west|north|south|central|gov|southeast|northeast)-[0-9]"'
readonly COMMENT_PATTERN='^[0-9]+:[[:space:]]*(#|//|\*|/\*)'
# Matches the resource type or the module name prefix, so kms_eks or aws_security_group.rds do not count.
readonly SERVICE_PATTERN='^resource[[:space:]]+"aws_(eks_cluster|db_instance|rds_cluster|opensearch_domain|elasticsearch_domain|elasticache_[a-z_]+|msk_cluster|ecs_cluster|redshift_cluster)"|^module[[:space:]]+"(eks|rds|opensearch|bastion|teleport|elasticache|aurora)(_|")'
readonly CONNECT_OUTPUT_PATTERN='^output[[:space:]]+"[^"]*(connect|access|next_step|how_to|usage|login)'

usage() {
  cat <<'EOF'
Usage: scan.sh [--strict] [PATH ...]

Scans every directory under PATH (default: .) that contains .tf files.
A directory is treated as a stack layer when its main.tf configures a
backend or Terraform Cloud; otherwise it is treated as a module.

  --strict   exit 1 when any WARN finding exists (default exit is 0)
  -h         show this help

Rules: missing-file, data-placement, locals-placement, main-contents,
variable-placement, output-placement, depends-on-position, tags-inline,
module-unpinned, hardcoded-id, hardcoded-region, connection-output
EOF
}

is_layer() {
  local main_tf="$1/main.tf"
  [[ -f "${main_tf}" ]] && grep -qE '^[[:space:]]+(cloud[[:space:]]*\{|backend[[:space:]]+")' "${main_tf}"
}

emit() {
  local level="$1" file="$2" line="$3" rule="$4" msg="$5"
  printf '%s\t%s:%s\t%s\t%s\n' "${level}" "${file}" "${line}" "${rule}" "${msg}"
}

check_layout() {
  local dir="$1" required
  for required in variables.tf outputs.tf; do
    [[ -f "${dir}/${required}" ]] || emit WARN "${dir}/${required}" 0 missing-file "every layer and module keeps ${required}"
  done
}

# One awk pass per file tracks top-level blocks by brace depth. It assumes
# terraform fmt style (block headers at column 0) and balanced braces, so
# heredocs containing unbalanced braces can skew results.
check_blocks() {
  local file="$1" layer="$2" base
  base="$(basename "${file}")"
  awk -v path="${file}" -v base="${base}" -v is_layer="${layer}" '
    function opens(s,   t)  { t = s; return gsub(/[{]/, "", t) }
    function closes(s,   t) { t = s; return gsub(/[}]/, "", t) }
    function out(level, ln, rule, msg) { printf "%s\t%s:%d\t%s\t%s\n", level, path, ln, rule, msg }
    function check_module() {
      if (src == "" || src ~ "^\\.\\.?/") return
      if (src ~ "^(git::|git@|github\\.com|https?://)") {
        if (src !~ "\\?ref=" || src ~ "\\?ref=(main|master|HEAD)(&|/|$)")
          out("WARN", block_line, "module-unpinned", "module " label ": git source has no immutable ?ref=")
      } else if (!has_ver) {
        out("WARN", block_line, "module-unpinned", "module " label ": registry source has no version")
      }
    }

    { trimmed = $0; sub(/^[[:space:]]+/, "", trimmed) }

    depth == 0 && type == "" && /^(resource|data|module|variable|output|locals|provider|terraform|moved|import|removed|check)[[:space:]"{]/ {
      type = $1
      label = $2
      if (type == "resource") label = $2 "." $3
      gsub(/"/, "", label); gsub(/[{]/, "", label)
      block_line = NR; src = ""; has_ver = 0; bad_prior = 0; is_header = 1

      if (type == "data" && base != "data.tf")
        out("WARN", NR, "data-placement", "data " label " belongs in data.tf")
      if (type == "locals" && base != "locals.tf")
        out("WARN", NR, "locals-placement", "locals block belongs in locals.tf")
      if (is_layer == 1 && base == "main.tf" && (type == "resource" || type == "module"))
        out("WARN", NR, "main-contents", type " " label " in main.tf; main.tf keeps only terraform, provider and workspace")
      if (type == "variable" && base != "variables.tf")
        out("INFO", NR, "variable-placement", "variable " label " is outside variables.tf")
      if (type == "output" && base != "outputs.tf")
        out("INFO", NR, "output-placement", "output " label " is outside outputs.tf")
    }

    !is_header && depth >= 1 && (type == "resource" || type == "data" || type == "module") &&
    trimmed != "" && trimmed !~ /^(#|\/\/|\/\*|\*)/ {
      attr = trimmed; sub(/[^A-Za-z0-9_].*$/, "", attr)
      if (depth == 1) {
        # count/for_each/provider/source/version may precede depends_on
        if (attr == "depends_on" && bad_prior)
          out("WARN", NR, "depends-on-position", type " " label ": depends_on is not the first attribute")
        if (attr != "depends_on" && attr != "count" && attr != "for_each" && attr != "provider" && attr != "source" && attr != "version")
          bad_prior = 1
        if (attr == "source") { src = trimmed; sub(/^[^=]*=[[:space:]]*"/, "", src); sub(/".*$/, "", src) }
        if (attr == "version") has_ver = 1
      }
      if (type != "data" && trimmed ~ /^tags[[:space:]]*=[[:space:]]*[{]/)
        out("WARN", NR, "tags-inline", type " " label ": inline tag map; use merge(local.common_tags, { ... })")
    }

    type != "" {
      depth += opens($0) - closes($0)
      is_header = 0
      if (depth <= 0) { if (type == "module") check_module(); type = ""; depth = 0 }
    }
  ' "${file}"
}

check_literals() {
  local file="$1" hit
  [[ "$(basename "${file}")" == "variables.tf" ]] && return 0

  grep -nE "${ID_PATTERN}" "${file}" | grep -vE "${COMMENT_PATTERN}" | while IFS= read -r hit; do
    emit WARN "${file}" "${hit%%:*}" hardcoded-id "literal resource or account ID; use a data source or variable"
  done
  grep -nE "${REGION_PATTERN}" "${file}" | grep -vE "${COMMENT_PATTERN}" | while IFS= read -r hit; do
    emit INFO "${file}" "${hit%%:*}" hardcoded-region "literal region; confirm it is intentional (for example ACM for CloudFront)"
  done
}

check_connection_output() {
  local dir="$1" outputs="$1/outputs.tf"
  [[ -f "${outputs}" ]] || return 0
  grep -hE '^(resource|module)[[:space:]]' "${dir}"/*.tf 2>/dev/null | grep -qiE "${SERVICE_PATTERN}" || return 0
  grep -qiE "${CONNECT_OUTPUT_PATTERN}" "${outputs}" && return 0
  emit WARN "${outputs}" 0 connection-output "creates a cluster, database or service but has no output with connection steps"
}

scan_dir() {
  local dir="$1" layer=0 file
  is_layer "${dir}" && layer=1
  check_layout "${dir}"
  for file in "${dir}"/*.tf; do
    [[ -f "${file}" ]] || continue
    check_blocks "${file}" "${layer}"
    check_literals "${file}"
  done
  check_connection_output "${dir}"
}

list_dirs() {
  local root
  for root in "$@"; do
    find "${root}" -name '*.tf' -type f -print0 | xargs -0 -n1 dirname
  done | grep -vE "${SKIP_DIRS}" | sort -u
}

print_report() {
  local results="$1"
  printf '%s\n' "${results}" | sort -s -t "${TAB}" -k2,2
  echo
  printf '%s\n' "${results}" | awk -F '\t' '
    { level[$1]++; rule[$3]++ }
    END {
      printf "Summary: %d WARN, %d INFO\n", level["WARN"], level["INFO"]
      for (r in rule) printf "  %-20s %d\n", r, rule[r] | "sort"
    }'
}

main() {
  local strict=0 paths=() dir results=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --strict) strict=1 ;;
      -h | --help) usage; return 0 ;;
      *) paths+=("$1") ;;
    esac
    shift
  done
  [[ ${#paths[@]} -eq 0 ]] && paths=(.)

  while IFS= read -r dir; do
    results+="$(scan_dir "${dir}")"$'\n'
  done < <(list_dirs "${paths[@]}")
  results="$(printf '%s' "${results}" | sed '/^$/d')"

  if [[ -z "${results}" ]]; then
    echo "No convention findings."
    return 0
  fi

  print_report "${results}"
  if [[ "${strict}" -eq 1 ]] && printf '%s\n' "${results}" | grep -q '^WARN'; then
    return 1
  fi
}

main "$@"
