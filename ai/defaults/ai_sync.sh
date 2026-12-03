#!/bin/bash

# Pull dotfiles, then relink. Symlinked content is already live after the pull;
# relinking only matters when a skill, command, or tool was added or removed.
function ai_sync() {
    local root="${__dotfiles_dir__:-${HOME}/.dotfiles}"

    if [[ ! -d "${root}/.git" ]]; then
        echo -e "${RED:-}No git repository at ${root}${NC:-}" >&2
        return 1
    fi

    echo -e "${CYAN:-}Syncing AI config from ${root}${NC:-}"
    if ! git -C "${root}" pull --ff-only --quiet; then
        echo -e "   ${RED:-}x${NC:-} pull failed (local changes or diverged history)" >&2
        return 1
    fi

    setup_ai_tools
}

# Plain `git pull` in ~/.dotfiles then relinks on its own. post-merge does not
# fire for `git pull --rebase`; use ai_sync for that case.
function __ai_install_post_merge_hook__() {
    local root="${1}"
    local marker="# ai-sync-hook"
    local git_dir hook

    git_dir="$(git -C "${root}" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
    hook="${git_dir}/hooks/post-merge"

    if [[ -f "${hook}" ]] && ! grep -q "${marker}" "${hook}"; then
        echo -e "   ${YELLOW:-}!${NC:-} post-merge hook exists and is not managed here; skipping"
        return 0
    fi

    mkdir -p "$(dirname "${hook}")"
    cat > "${hook}" <<EOF
#!/usr/bin/env bash
${marker}
# Managed by ai/setup.sh. Relinks AI skills, commands, and instructions after a pull.
export AI_SKIP_MIGRATE=1
export __dotfiles_dir__="${root}"
source "${root}/ai/setup.sh" && setup_ai_tools >/dev/null 2>&1 && echo "ai: relinked skills, commands, and instructions"
exit 0
EOF
    chmod +x "${hook}"
}
