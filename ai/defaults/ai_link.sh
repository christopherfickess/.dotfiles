#!/bin/bash
# Link tool-neutral sources (instructions, commands) into each AI tool's live paths.
# Relies on __ai_link_file_or_dir__ from ai/setup.sh.

# One persona file feeds Claude Code and Codex. Cursor user rules live in its
# settings database, so there is no file to link for Cursor.
function __ai_link_instructions__() {
    local master="${1}"

    if [[ ! -f "${master}" ]]; then
        echo -e "   ${YELLOW:-}!${NC:-} no persona file at ${master}"
        return 0
    fi

    if [[ -d "${HOME}/.claude" ]]; then
        __ai_link_file_or_dir__ "${master}" "${HOME}/.claude/CLAUDE.md" \
            && echo -e "   ${GREEN:-}✓${NC:-} instructions → ~/.claude/CLAUDE.md"
    fi
    if [[ -d "${HOME}/.codex" ]]; then
        __ai_link_file_or_dir__ "${master}" "${HOME}/.codex/AGENTS.md" \
            && echo -e "   ${GREEN:-}✓${NC:-} instructions → ~/.codex/AGENTS.md"
    fi
}

# Per-file links, so commands that plugins drop into the same directory survive.
# Codex has no commands directory; its skills cover that role.
function __ai_link_commands__() {
    local commands_src="${1}"
    local tool_home file name linked

    mkdir -p "${commands_src}"

    for tool_home in "${HOME}/.cursor" "${HOME}/.claude"; do
        [[ -d "${tool_home}" ]] || continue
        mkdir -p "${tool_home}/commands"
        linked=0

        for file in "${commands_src}"/*.md; do
            [[ -f "${file}" ]] || continue
            name="$(basename "${file}")"
            [[ "${name}" == "README.md" ]] && continue
            __ai_link_file_or_dir__ "${file}" "${tool_home}/commands/${name}" && linked=$((linked + 1))
        done

        __ai_prune_links__ "${tool_home}/commands" "${commands_src}"
        [[ "${linked}" -gt 0 ]] && echo -e "   ${GREEN:-}✓${NC:-} ${linked} command(s) → ${tool_home/#${HOME}/\~}/commands"
    done
    return 0
}

# Remove dead links that point into the repo (a skill or command was renamed or
# deleted). Links owned by anything else are never touched.
function __ai_prune_links__() {
    local dir="${1}"
    local owner="${2}"
    local entry target

    for entry in "${dir}"/*; do
        [[ -L "${entry}" && ! -e "${entry}" ]] || continue
        target="$(readlink "${entry}" 2>/dev/null || true)"
        [[ "${target}" == "${owner}"/* ]] || continue
        rm -f "${entry}"
        echo -e "   ${YELLOW:-}-${NC:-} pruned dead link: ${entry/#${HOME}/\~}"
    done
    return 0
}
