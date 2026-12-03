#!/bin/bash

# First run on a machine only. A fresh age key here could never decrypt the
# other machine's bundles, so refuse unless the shared key was copied first.
function __cursor_init__() {
    [[ -f "${__cursor_config_dir__}/config.toml" ]] && return 0

    if [[ ! -f "${__cursor_config_dir__}/age.key" && -z "${CURSOR_SYNC_ALLOW_NEW_KEY:-}" ]]; then
        __cursor_err__ "no age key at ${__cursor_config_dir__}/age.key"
        echo -e "     Copy it from your other machine (chmod 600), then re-run cursor_update." >&2
        echo -e "     First machine ever? Run: ${__COMMAND_COLOR__:-}CURSOR_SYNC_ALLOW_NEW_KEY=1 cursor_update${NC:-}" >&2
        return 1
    fi

    __cursor_sync__ init \
        --device-id "$(__cursor_device_id__)" \
        --store-repo "${__cursor_store_dir__}" \
        --workspace "${__cursor_workspace_slug__}=${__cursor_workspace_path__}" \
        --encryption age \
        --yes
}

# Fast-forward only so a local edit in the checkout never turns into a merge commit.
function __cursor_pull_repo__() {
    local dir="${1}"
    local before after
    before="$(git -C "${dir}" rev-parse --short HEAD)"

    if ! git -C "${dir}" pull --ff-only --quiet; then
        __cursor_warn__ "pull failed in ${dir} (local changes or diverged history)"
        return 1
    fi

    after="$(git -C "${dir}" rev-parse --short HEAD)"
    if [[ "${before}" == "${after}" ]]; then
        __cursor_ok__ "tool repo up to date (${after})"
    else
        __cursor_ok__ "tool repo updated ${before} -> ${after}"
    fi
}

# One command per machine: clone if missing, init if needed, pull, reinstall
# hooks/MCP/timer for this OS, then ingest whatever the other machines pushed.
function cursor_update() {
    if [[ "${__OS_TYPE:-}" == "windows" ]]; then
        __cursor_err__ "Git Bash is not supported. Run cursor_update inside WSL."
        return 1
    fi

    cursor_clone || return 1
    __cursor_init__ || return 1

    echo -e "${CYAN:-}Updating cursor-chat-sync${NC:-}"
    __cursor_pull_repo__ "${__cursor_repo_dir__}" || return 1

    # install is idempotent and picks launchd (macOS) or systemd (WSL/Linux) by itself.
    __cursor_sync__ install >/dev/null || return 1
    __cursor_ok__ "hooks, MCP server, and pull timer installed"

    local pull_output
    pull_output="$(__cursor_sync__ pull)" || return 1
    echo "${pull_output}" | sed 's/^/     /'

    # Native sidebar merge needs Cursor closed, so never run it from here.
    if echo "${pull_output}" | grep -qE 'pending_native_merges: [1-9]'; then
        echo -e "   Close Cursor, then run: ${__COMMAND_COLOR__:-}cursor-sync merge${NC:-}"
    fi
}
