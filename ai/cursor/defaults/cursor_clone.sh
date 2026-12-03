#!/bin/bash

function __cursor_clone_one__() {
    local url="${1}"
    local dest="${2}"

    if [[ -d "${dest}/.git" ]]; then
        __cursor_ok__ "already cloned: ${dest}"
        return 0
    fi
    if [[ -e "${dest}" ]]; then
        __cursor_err__ "${dest} exists but is not a git repo"
        return 1
    fi

    mkdir -p "$(dirname "${dest}")"
    if git clone --quiet "${url}" "${dest}"; then
        __cursor_ok__ "cloned ${url##*/} -> ${dest}"
        return 0
    fi

    __cursor_err__ "clone failed: ${url}"
    echo -e "     Private repo. Run: ${__COMMAND_COLOR__:-}gh auth login && gh auth setup-git${NC:-}" >&2
    return 1
}

# Clone the tool repo to ~/git/<repo> and the encrypted store next to the config.
function cursor_clone() {
    if ! command -v git >/dev/null 2>&1; then
        __cursor_err__ "git is not installed"
        return 1
    fi

    echo -e "${CYAN:-}Cloning cursor-chat-sync${NC:-}"
    __cursor_clone_one__ "${__cursor_repo_url__}" "${__cursor_repo_dir__}" || return 1
    __cursor_clone_one__ "${__cursor_store_url__}" "${__cursor_store_dir__}" || return 1
}
