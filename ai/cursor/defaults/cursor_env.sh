#!/bin/bash
# Paths, URLs, and small helpers shared by the cursor-chat-sync functions.
# Override any value from bash_dir/env.sh before this file is sourced.

__cursor_repo_url__="${CURSOR_SYNC_REPO_URL:-https://github.com/christopherfickess/cursor-chat-sync.git}"
__cursor_store_url__="${CURSOR_SYNC_STORE_URL:-https://github.com/christopherfickess/cursor-chat-sync-store.git}"

# Tool repo lives under ~/git/<repo>. The encrypted store stays outside ~/git
# so Cursor does not watch or index hundreds of MB of ciphertext in the workspace.
__cursor_repo_dir__="${CURSOR_SYNC_REPO_DIR:-${HOME}/git/$(basename "${__cursor_repo_url__}" .git)}"
__cursor_store_dir__="${CURSOR_SYNC_STORE_DIR:-${HOME}/.cursor-sync-store}"
__cursor_config_dir__="${CURSOR_SYNC_CONFIG_DIR:-${HOME}/.config/cursor-sync}"

# Logical workspace name. Must be identical on every machine so threads map across.
__cursor_workspace_slug__="${CURSOR_SYNC_WORKSPACE_SLUG:-git}"
__cursor_workspace_path__="${CURSOR_SYNC_WORKSPACE_PATH:-${HOME}/git}"

function __cursor_ok__()   { echo -e "   ${GREEN:-}✓${NC:-} $*"; }
function __cursor_warn__() { echo -e "   ${YELLOW:-}!${NC:-} $*"; }
function __cursor_err__()  { echo -e "   ${RED:-}x${NC:-} $*" >&2; }

# cursor-chat-sync needs Python 3.11+ (tomllib). Ubuntu 22.04 WSL ships 3.10.
function __cursor_python__() {
    local candidate
    for candidate in python3.14 python3.13 python3.12 python3.11 python3; do
        command -v "${candidate}" >/dev/null 2>&1 || continue
        if "${candidate}" -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
            command -v "${candidate}"
            return 0
        fi
    done
    return 1
}

# Run the CLI from the checkout so it always uses the code that was just pulled.
function __cursor_sync__() {
    local py
    py="$(__cursor_python__)" || { __cursor_err__ "Python 3.11+ not found"; return 1; }
    PYTHONPATH="${__cursor_repo_dir__}/src${PYTHONPATH:+:${PYTHONPATH}}" "${py}" -m cursor_sync.cli "$@"
}

function __cursor_device_id__() {
    local name
    name="${CURSOR_SYNC_DEVICE_ID:-$(hostname -s 2>/dev/null || hostname)}"
    echo "${name}" | tr '[:upper:]' '[:lower:]'
}
