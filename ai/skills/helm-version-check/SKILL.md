---
name: helm-version-check
description: Look up the real latest Helm chart version, container image tag, or GitHub release with a live query instead of memory, and report each answer with its source and timestamp. Use whenever a task involves choosing, bumping, pinning, or auditing a Helm chart version, appVersion, container image tag, Flux HelmRelease or OCIRepository version, Chart.yaml dependency, operator release, or the question "what is the latest version of X". Also use before writing any version number into values.yaml, Chart.yaml, Terraform helm_release, or Kubernetes manifests.
---

# Helm version check

Models do not know current versions. Training data is months to years old, and chart, image, and release numbers move weekly. A version written from memory is a guess that looks like a fact. This skill replaces the guess with a live lookup.

## The rule

**Never state or write a "latest" version that you did not look up in this session.** If a lookup fails, say the version is unverified. Do not fall back to a remembered number.

## Four things called "version"

| What | Where it lives | Lookup |
|---|---|---|
| Chart version | `Chart.yaml` `version`, HelmRelease `spec.chart.spec.version` | `latest.sh chart` |
| appVersion | `Chart.yaml` `appVersion`. Informational only; it does not control the image | `latest.sh chart` |
| Image tag the pod runs | rendered from `values.yaml` (`image.tag`, defaulting to appVersion in many charts) | `latest.sh images` |
| Project release | upstream GitHub release | `latest.sh release` |

The chart version and the image tag move independently. A chart can bump with no image change, and a values override can pin an image the chart never mentions. Answer "what pod version will this deploy" with `images`, not by reading `appVersion`.

## Tool

`scripts/latest.sh`, in the directory that contains this `SKILL.md`. It needs `helm`, `jq`, `curl`, and `gh` for releases. It runs on macOS system bash.

```bash
bash scripts/latest.sh chart   jetstack/cert-manager --versions 3     # configured helm repo
bash scripts/latest.sh chart   teleport-kube-agent --repo https://charts.releases.teleport.dev
bash scripts/latest.sh chart   oci://ghcr.io/fluxcd-community/charts/flux2
bash scripts/latest.sh images  jetstack/cert-manager --version v1.19.0   # pods this chart version deploys
bash scripts/latest.sh images  mattermost/mattermost-operator -f values.yaml
bash scripts/latest.sh image   quay.io/cilium/cilium                      # newest stable tag + digest
bash scripts/latest.sh image   ghcr.io/fluxcd/helm-controller --top 8
bash scripts/latest.sh release cilium/cilium --top 5
```

Every result prints `source` and `checked_at`. Copy both into your answer.

What it does for you:
- `chart` runs `helm repo update <repo>` first. A stale local index is the usual cause of an old "latest".
- `image` works against Docker Hub, ghcr.io, quay.io, registry.k8s.io, and public.ecr.aws with no login. It sorts tags numerically, so `3.5.10` ranks above `3.5.9`. The default filter keeps only `x.y.z` or `vX.Y.Z`, which excludes `-rc`, `-alpine`, and `nightly`. Override it with `--filter REGEX` for a variant such as `-ubi`.
- `image` returns the digest of the newest tag, for pinning.
- `release` flags prereleases and shows dates.

## Workflow

1. **Name the question.** Chart, image, or release? Which source of truth? If the user said "latest" with no context, check the next section before looking anything up.
2. **Look it up** with the tool. Run `chart` and `images` together when the goal is a bump: the chart tells you what is available, and `images` tells you what will run.
3. **Cross-check one level up** when the result will be written into a file: compare `chart` appVersion, the `images` output, and `release` for the same project. Disagreement is a finding, not noise.
4. **Report** in the table format below.
5. **Change files only when asked.** When bumping, edit the version field and nothing else. Then run `helm lint` and `helm template` on the result.

## Decide which "latest" the user means

"Latest" is ambiguous. Resolve it or ask.

- **Stable vs prerelease.** The tool skips prereleases. Cilium shows `v1.21.0-pre.5` as the newest release, but `v1.20.5` is the stable one.
- **Backports.** GitHub's "latest" is the newest non-prerelease by date, not the highest number. Cilium published `v1.18.17` seconds after `v1.20.5`. Use the highest version on the branch you run, not the most recent release.
- **Supported or ESR vs newest.** Mattermost has ESR releases that are not the newest. Ask which track the environment follows before recommending a server version. Check the project's release policy rather than guessing.
- **Kubernetes compatibility.** `chart` prints `kubeVersion`. Compare it against the cluster's version before recommending a bump. A chart that needs a newer Kubernetes than the cluster is a regression.
- **Major version jumps.** Read the release notes before recommending one: `gh release view <tag> -R owner/repo`. Helm does not upgrade CRDs from a chart's `crds/` directory. Say so when a bump includes CRD changes.

## Operators and CRDs: the server image is not in the chart

Operator charts render the operator, not the workload. `images mattermost/mattermost-operator` returns only the operator image. The Mattermost server version comes from the `Mattermost` custom resource (`spec.version` or `spec.image`), which the chart does not contain. For an operator-managed workload, look up the operator chart and the workload image separately, and check which versions the operator supports.

## Pinning

- Pin an exact version. Avoid `latest`, floating major tags, and wide semver ranges in anything that reaches a cluster.
- For hardened or air-gapped environments, pin by digest as well: `repo:tag@sha256:...`. The `image` output gives the digest. Re-resolve the digest when you change the tag.
- In Flux, set `spec.chart.spec.version` exactly. Changing a range to an exact value changes behavior, so call it out.

## What is running now (read-only)

Compare "installed" against "latest" only after confirming the target:

```bash
kubectl config current-context                       # confirm which cluster first
helm list -A -o json | jq -r '.[] | "\(.namespace)/\(.name)  chart=\(.chart)  app=\(.app_version)"'
kubectl get helmrelease -A -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,VER:.status.lastAppliedRevision
kubectl get pods -A -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{"\t"}{range .spec.containers[*]}{.image}{" "}{end}{"\n"}{end}'
```

Do not run these against a cluster the user did not name. Production is the default assumption you should avoid.

## Private registries

The tool reads public registries only. For private ones, use the cloud CLI and still report source and time:

```bash
aws ecr describe-images --repository-name NAME --query 'sort_by(imageDetails,&imagePushedAt)[-5:].[imageTags,imagePushedAt]'
az acr repository show-tags -n REGISTRY --repository NAME --orderby time_desc --top 5
```

If you have no credentials for the registry, say the image version is unverified.

## Report format

| Item | Value | Source | Checked (UTC) |
|---|---|---|---|
| cert-manager chart | v1.21.3 | `helm repo update jetstack`, https://charts.jetstack.io | 2026-12-03T15:39Z |
| cert-manager image | v1.21.3 | `helm template jetstack/cert-manager` | 2026-12-03T15:39Z |
| cilium release | v1.20.5 stable | GitHub API cilium/cilium | 2026-12-03T15:39Z |

Rules for the report:
- Every row has a source and a time. A row without them is a guess.
- State the stability class (stable, prerelease, backport).
- Surface `truncated: YES` from the tool. On Docker Hub, anonymous access sees only the 1000 most recently pushed tags. That is enough for most repos, but say so for repos with heavy nightly pushes.
- List anything you could not verify, with the reason (no network, private registry, rate limit).

## Limits

- Rate limits: Docker Hub allows 180 anonymous API calls per window and GitHub allows 60 unauthenticated calls per hour. `gh` is authenticated and avoids the GitHub limit.
- `images` renders with chart defaults plus any `-f` or `--set` you pass. Charts with required values fail to render; pass them, or say the images are unverified.
- Images referenced only by CRDs, operators, init jobs created at runtime, or `tpl` values may not show up in the render.
- `helm repo update` changes the local helm cache, nothing else. The tool never edits files and never contacts a cluster.
