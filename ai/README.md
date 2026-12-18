# AI agents & skills (tool-agnostic)

Source of truth for shared AI config across machines and tools. Edit here, commit, and every tool picks it up.

```text
~/.dotfiles/ai/
├── README.md
├── setup.sh           ← setup_ai_tools: link everything into live tool paths
├── defaults/
│   ├── ai_link.sh     ← persona + command linking, dead-link pruning
│   └── ai_sync.sh     ← ai_sync, git post-merge hook
├── skills/<name>/     ← Agent Skills (SKILL.md + refs)
├── commands/<name>.md ← slash-command prompts
├── instructions/
│   └── master.md      ← the global persona, single source
├── agents/            ← shared agent personas (OpenCode)
├── opencode/          ← OpenCode config and instructions
└── cursor/            ← cursor-chat-sync functions (cursor_clone, cursor_update)
```

## Where each source lands

| Source | Cursor | Claude Code | Codex | OpenCode |
|--------|--------|-------------|-------|----------|
| `skills/<name>/` | `~/.cursor/skills/<name>` | `~/.claude/skills/<name>` | `~/.codex/skills/<name>` | not linked |
| `commands/<name>.md` | `~/.cursor/commands/` | `~/.claude/commands/` | none (use a skill) | not linked |
| `cursor/rules/<name>.mdc` | `~/.cursor/rules/<name>.mdc` | none | none | not linked |
| `instructions/master.md` | none (Cursor gets `cursor/rules/`) | `~/.claude/CLAUDE.md` | `~/.codex/AGENTS.md` | not linked yet |
| `agents/` | not linked | not linked | not linked | `~/.config/opencode/agent` |
| `opencode/` | n/a | n/a | n/a | `~/.config/opencode` |

Everything is a symlink (junction on Windows Git Bash), so a `git pull` updates content immediately. Relinking only matters when something is added or removed.

Only names that exist in this repo are managed. Files and skills that other tools put in the same directories are left alone, and a real file at a link target is moved to `<name>.bak.<timestamp>` first.

## Commands

```bash
ai_sync            # git pull --ff-only in ~/.dotfiles, then relink
setup_ai_tools     # relink only
myhelp_ai          # cheat sheet
```

`setup_ai_tools` also installs a git `post-merge` hook in `~/.dotfiles`, so a plain `git pull` relinks by itself. The hook does not fire for `git pull --rebase`; use `ai_sync` there. An existing post-merge hook that this repo did not create is never overwritten.

## Adding things

- **Skill:** `ai/skills/<name>/SKILL.md` with `name` and `description` frontmatter. Keep it tool-neutral; a skill that names Cursor-only tools will not make sense in Claude or Codex.
- **Command:** `ai/commands/<name>.md`.
- **Persona change:** edit `ai/instructions/master.md` once. Claude and Codex both read it.

Do not edit skills under `~/.cursor/skills` after linking. Those entries are links into this repo.

## Not synced yet

- OpenCode still reads its own files in `opencode/instructions/`, which restate parts of `master.md`.
- Only Cursor rules in `cursor/rules/` are linked. Other files in `~/.cursor/rules/` are left alone.
- MCP servers differ per tool and are configured by hand.

## Windows notes

Directory junctions (`mklink /J`) are used when available, so no admin rights or Developer Mode are needed. On macOS and Linux, `ln -sfn` is used. Windows Cursor reads the Windows profile, not the WSL home, so a WSL-only clone of this repo does not reach Cursor.exe.
