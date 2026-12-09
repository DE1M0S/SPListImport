# CLAUDE.md

The project context for all AI tools lives in `AGENTS.md`. It is imported
here so Claude Code loads it automatically:

@AGENTS.md

Claude-specific notes:

- Start the session by reading `docs/HANDOFF.md`. End it with `docs/SESSION_CLOSE.md`.
- OpenSpec skills are available as `/openspec-propose`, `/openspec-apply-change`,
  `/openspec-archive-change` (and others). They live in `.agents/skills/`, which
  `.claude/skills/` links to. These files are generated: do not hand-edit them.
- Write everything in this repository in English, even when the conversation
  is in German.
