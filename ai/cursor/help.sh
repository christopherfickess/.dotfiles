#!/bin/bash

function myhelp_cursor() {
    echo -e "${__HEADER_COLOR__:-}Cursor chat sync (cursor-chat-sync)${NC:-}"
    echo -e "  ${__COMMAND_COLOR__:-}cursor_clone${NC:-}     Clone tool repo to ${__cursor_repo_dir__} and the encrypted store"
    echo -e "  ${__COMMAND_COLOR__:-}cursor_update${NC:-}    Clone if missing, init, pull, reinstall hooks/MCP/timer, ingest new threads"
    echo -e "  ${__COMMAND_COLOR__:-}cursor-sync status${NC:-}  List synced threads and git drift warnings"
    echo -e "  ${__COMMAND_COLOR__:-}cursor-sync merge${NC:-}   Push synced threads into the Cursor sidebar (Cursor must be closed)"
    echo -e "  Reload the Cursor window after the first install so hooks and MCP load."
    echo -e "  Overrides: CURSOR_SYNC_REPO_URL, CURSOR_SYNC_STORE_URL, CURSOR_SYNC_DEVICE_ID"
}
