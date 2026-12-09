# Changelog

## v1.0.0 - 2026-12-09

First release.

### Added
- `add`, `rm`, `ls` to run Claude Code in named tmux sessions with Remote Control on; `add` prints the Remote Control link and answers Claude's folder trust question.
- `status` for the service, settings and sessions; `status NAME` for one session's details, with its last prompt and reply.
- `restore` brings back sessions whose tmux session is gone, resuming their conversation. The service does this at start, e.g. after a reboot.
- Telegram bot: `/add`, `/rm`, `/ls`, `/status`, `/restore`, `/help`, limited to one chat and optionally to some users, and to folders inside the base folder.
- `config` for the bot token, chat, allowed users, base folder and Claude flags (default `--permission-mode auto`).
- `start`, `stop` for the systemd user service; `-x` to run it in the foreground. Stopping or restarting it leaves the sessions running.
- Install with one command, to `/opt/tclaude` (linked as `/usr/local/bin/tclaude`) or `~/.local/tclaude`. Settings and sessions are always per user, in `~/.local/tclaude`. Bash and POSIX `sh` builds; the installer picks one and verifies its SHA-256 checksum.
- `-U` to update; sessions stay up.
