#!/bin/bash
# Cursor chat-sync functions. Definitions only: deploy.sh sources this on every
# shell start, so nothing here may touch the network or the disk.

__ai_cursor_dir__="${__ai_cursor_dir__:-${__dotfiles_dir__:-${HOME}/.dotfiles}/ai/cursor}"

function __source_ai_cursor_files__() {
    local file
    # Order matters: cursor_env.sh defines the vars the other files read.
    for file in defaults/cursor_env.sh defaults/cursor_clone.sh defaults/cursor_update.sh help.sh; do
        [[ -f "${__ai_cursor_dir__}/${file}" ]] && source "${__ai_cursor_dir__}/${file}"
    done

    unset -f __source_ai_cursor_files__
}

__source_ai_cursor_files__
