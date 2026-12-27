# Changelog

## v1.5.0 - 2026-12-27

### Added
- `restart NAME -p PROFILE` and `/restart NAME -p PROFILE`: give an existing session a profile (`browser`), keeping its conversation.
- `ls` and `/ls` show each session's Claude conversation id.

## v1.4.0 - 2026-12-27

### Added
- `restart NAME` and `/restart NAME`: exit Claude and start it again in the same conversation, with the current permission mode, model, effort and flags. Refused while Claude is working, unless you add `-f`.
- `history [COUNT]` and `/history`: past conversations with their id, name, folder and last message.
- `resume ID [-n NAME] [-p PROFILE]` and `/resume`: open a past conversation in a new session, under its old name or a new one, with or without a browser.

### Fixed
- After a reboot, only the first browser session got its browser window back. Now every running browser session does.
- `restore` no longer opens another conversation of the same folder when a session's own conversation doesn't exist (e.g. nothing was typed in it yet).

## v1.3.0 - 2026-12-24

### Added
- Profiles: `tclaude add NAME [PATH] -p PROFILE` and `/add NAME [PATH] -p PROFILE` in Telegram. One profile so far, `browser`: the session gets its own window in a Chromium shared by all browser sessions (one profile, so logins are shared), and the Chrome DevTools MCP server, attached to it. See "Browser profile" in the README.
- `ls`, `/ls` and `status NAME` show the profile; `status NAME` shows whether the session's browser window is open.
- `restore NAME` reopens the browser window of a running browser session; the service brings the browser back on its own for running browser sessions (e.g. after logging in to the desktop).

## v1.2.0 - 2026-12-10

### Changed
- The permission mode is now an advanced setting, `--permission-mode` (default `auto`, as before), next to the model and effort. The basic Claude flags (`-a`) are now empty by default.

### Compatibility
- Settings from earlier versions keep working. The next `tclaude config` moves `--permission-mode` out of the Claude flags into the new setting.

## v1.1.0 - 2026-12-10

### Added
- `save` (and `/save` in Telegram) saves the state of every session at once, e.g. before a reboot.
- Advanced settings: `config` asks for them if you want, or take them as options: `--interval` (how often the service saves, default 2 minutes), `--on-close forget|keep`, `--restore-at-boot yes|no`, `--trust yes|no`, `--link-wait`, `--notify restore,close,exit`, `--model`, `--effort`.
- New sessions run Opus at medium effort by default (`--model opus --effort medium`); `--model default` / `--effort default` leave it to Claude's own setting. A session keeps its model and effort when restored.
- `status` shows the advanced settings.

### Changed
- A session you close yourself (by exiting its tmux session) is now forgotten, like `rm`, instead of staying in `ls` as stopped and coming back at the next service start. Only sessions lost to a reboot are restored. With `--on-close keep` it stays in `ls` as `closed` instead.
- The service saves the state of sessions every 2 minutes instead of every minute (like the tool tclaude replaces; see `--interval`).
- After a reboot, a session whose tmux shell was open without Claude comes back as just the tmux shell. `restore NAME` starts Claude in it.
- `restore` without names no longer starts Claude in open sessions where it has exited; name the session to do that.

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
