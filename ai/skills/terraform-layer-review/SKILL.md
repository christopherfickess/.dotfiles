---
name: terraform-layer-review
description: Review a Terraform stack layer or module against house conventions and report findings with file and line. Checks file layout (main.tf holds only terraform, provider and workspace; data in data.tf; locals in locals.tf; variables.tf and outputs.tf present), depends_on position, tag maps built from a locals map, unpinned module sources, hardcoded IDs and account numbers, and connection-step outputs. Use when asked to review, audit, lint, or check Terraform, a layer such as 01-network, a module, a Terraform PR, or whether a stack follows conventions. Also use to plan the file-move refactor that fixes layout findings.
---

# Terraform layer review

Reports where Terraform deviates from the house conventions. Report only by default. Edit files only when the user asks for fixes.

## Workflow

1. **Scope.** Take the path the user names. If they name nothing, use the repo root. A directory with `.tf` files is one unit. A directory whose `main.tf` configures `cloud {}` or a `backend` is a **layer**; anything else is a **module**.
2. **Run the scan.** From the directory that contains this `SKILL.md`:

   ```bash
   bash scripts/scan.sh <path> [<path> ...]
   ```

   Output is tab-separated `LEVEL  path:line  rule  message`, then a summary. WARN is a convention break. INFO is worth a look. Add `--strict` to exit 1 on any WARN (for CI).
3. **Judgment pass.** The script only sees patterns. Read the flagged files and the checks in the next section, then drop false positives and add what the script cannot see.
4. **Report.** Group by layer, then by rule. Use the format below.
5. **Stop.** Ask which findings to fix. Do not edit on your own.

## What the script checks

| Rule | Convention | Level |
|---|---|---|
| `missing-file` | Every layer and module has `variables.tf` and `outputs.tf` | WARN |
| `data-placement` | Every `data` block lives in `data.tf` | WARN |
| `locals-placement` | Every `locals` block lives in `locals.tf` | WARN |
| `main-contents` | In a layer, `main.tf` has no `resource` or `module` blocks | WARN |
| `depends-on-position` | `depends_on` is the first attribute in a resource, module, or data block | WARN |
| `tags-inline` | Tags come from `merge(local.common_tags, {...})`, not a literal map | WARN |
| `module-unpinned` | Git module sources carry an immutable `?ref=`; registry sources carry `version` | WARN |
| `hardcoded-id` | No literal `vpc-`, `subnet-`, `ami-` IDs or 12-digit account IDs outside `variables.tf` | WARN |
| `connection-output` | A layer that creates a cluster, database, or service has an output with connection steps | WARN |
| `variable-placement`, `output-placement` | Variables and outputs sit in their own files | INFO |
| `hardcoded-region` | Region literals are intentional (CloudFront ACM, for example) | INFO |

Tolerances, so the report stays honest:
- `count`, `for_each`, `provider`, `source`, and `version` may come before `depends_on`.
- `tags` inside a `data` block is a lookup filter, not tagging, and is ignored.
- In a module (not a layer), `main.tf` may hold resources.
- Local-path modules (`./`, `../`) are not checked for pins.

## Judgment pass: what the script cannot see

For each layer, check these and add findings the scan missed.

- **Data sources over hardcoded values.** Account ID, partition, region, VPC, and subnet lookups should come from `data` blocks (`aws_caller_identity`, `aws_partition`, `aws_region`, tag-filtered `aws_vpc`). A literal in an ARN is a bug waiting for a second account.
- **Tag format.** Match the existing map keys before suggesting new ones. If the provider has `default_tags` and `locals` also holds `common_tags`, check the two do not drift apart.
- **Connection outputs.** The scan only checks that one exists. Read it: it should be an actual CLI command a newcomer could run, built from interpolated values, not a raw ARN or endpoint.
- **Repeated expressions.** The same string or expression three times belongs in `locals`.
- **Security and state.** Note public endpoints, wide CIDRs, `0.0.0.0/0` rules, unencrypted storage, disabled logging, secrets in plain variables, and anything that changes state when moved (renamed resource addresses need `moved` blocks).
- **Cross-layer reads.** `tfe_outputs` or remote-state reads should come from the layers the header doc says they depend on.
- **Staging vs production drift.** Layers that exist in both environments should have the same file set. Compare:

  ```bash
  diff <(ls staging/terraform/aws/01-network) <(ls production/terraform/aws/01-network)
  ```

## Report format

```markdown
## 02-security  (layer, 9 WARN)

| File:line | Rule | Finding | Fix |
|---|---|---|---|
| main.tf:62 | data-placement | `data.tfe_outputs.network` | Move to `data.tf` |
| main.tf:84 | main-contents | `module.kms_eks` | Move to `kms.tf` |

Judgment notes
- ...
```

Rules for the report:
- One row per finding. No grouping across files that hides a line number.
- Name the target file for every placement fix. For `main-contents`, pick a name by what the block is (`kms.tf`, `waf.tf`, `security-group.tf`), and reuse names that already exist in sibling layers.
- Lead with a one-line count per layer, then a short list of anything that is a bug rather than style (hardcoded account IDs, unpinned modules, public exposure).
- State what was not checked. If a layer was skipped or the scan could not parse a file, say so.

## Fix mode (only when asked)

File-move fixes must not change infrastructure.

1. Move blocks verbatim. Do not rename resources, reorder arguments, or reformat while moving.
2. Run `terraform fmt -check` and `terraform init -backend=false && terraform validate` in each touched layer.
3. If a plan is possible, it must show **no changes**. If a layer uses Terraform Cloud and a local plan is not available, say plan was not run. Do not claim equivalence.
4. Do staging and production together so the layouts do not diverge.
5. Anything that changes behavior (adding a `moved` block, pinning a module, replacing an account ID with a data source) is a separate commit from pure moves, so the move commit can be reviewed by confirming the diff is only relocations.

## Limits

- The scan assumes `terraform fmt` style: block headers start at column 0 and braces balance. A heredoc with unbalanced braces can skew one file.
- `hardcoded-id` matches common ID shapes and `arn:aws` account numbers. It does not catch every secret or hostname.
- `connection-output` is a name heuristic: an output whose name contains `connect`, `access`, `next_step`, `how_to`, `usage`, or `login`.
- Written for the layered-stack convention (`01-network` through `06-monitoring`). It works on any Terraform directory, but `main-contents` only fires where a backend or `cloud {}` block marks a layer.
