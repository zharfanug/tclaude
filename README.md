# tclaude

Run [Claude Code](https://claude.com/claude-code) in named tmux sessions with Remote Control on, so you can carry on from claude.ai or the Claude app. Sessions come back after a reboot, resuming their conversation, and a Telegram bot can start, stop and list them.

```
$ tclaude add api my-api
Started api in ~/repo/my-api
Remote Control: https://claude.ai/code/session_01AbC...

$ tclaude ls
NAME  FOLDER         PROFILE  STATE           CREATED           CLAUDE ID                             REMOTE CONTROL
api   ~/repo/my-api  -        running (idle)  2026-12-09 22:00  445f254a-3c1d-4e8b-9a70-5d2f6b8c1e94  https://claude.ai/code/session_01AbC...
```

## Install

System-wide (program in `/opt/tclaude`, available to all users as `tclaude`):

```sh
curl -fsSL https://github.com/zharfanug/tclaude/releases/latest/download/install.sh | sudo sh
```

Current user only (installs to `~/.local/tclaude`):

```sh
curl -fsSL https://github.com/zharfanug/tclaude/releases/latest/download/install.sh | sh
```

No curl? Use `wget -qO- <url> | sh` instead.

The installer uses the bash build when bash is available and the POSIX `sh` build otherwise, and verifies the download against its published SHA-256 checksum.

Either way, settings and sessions belong to the user who runs `tclaude`, in `~/.local/tclaude`, and the service is a systemd user service. Run `tclaude` as yourself, not as root.

Requirements:
- `tmux` and `claude` (logged in)
- `python3`, version 3.7 or newer. Only the standard library is used: no pip and no virtualenv.
- systemd for the service (restore at boot, Telegram bot)

## Quick start

```sh
tclaude config                   # bot token, chat id, base folder, Claude flags
tclaude start                    # service: Telegram bot + restore at boot
sudo loginctl enable-linger $USER   # keep it running when you log out, and start it at boot
tclaude add api my-api           # ~/repo/my-api if the base folder is ~/repo
```

## Usage

```
tclaude add NAME [PATH] [-p PROFILE] [-- CLAUDE_FLAGS...]
tclaude rm NAME
tclaude ls
tclaude status [NAME]
tclaude restore [NAME...]
tclaude restart [-f] NAME [-p PROFILE]
tclaude history [COUNT|all]
tclaude resume ID [-n NAME] [-p PROFILE] [-- CLAUDE_FLAGS...]
tclaude save
tclaude config [-k TOKEN] [-c CHAT] [-u IDS] [-b DIR] [-a FLAGS] [advanced settings]
tclaude start | stop
```

| Command | Description |
|---|---|
| `add NAME [PATH]` | Start tmux session `NAME` in `PATH` running `claude -n NAME --remote-control NAME`, and print the Remote Control link. A `PATH` that doesn't start with `/` is inside the base folder; no `PATH` means the base folder. Flags after `--` are passed to `claude`, on top of the configured ones (a `--permission-mode`, `--model` or `--effort` given there wins). `-p browser` gives the session a browser, see [Browser profile](#browser-profile) |
| `rm NAME` | End Claude and the tmux session `NAME` |
| `ls` | List sessions: folder, profile, state, when created, Claude conversation id, Remote Control link |
| `status` | The service, bot settings and sessions |
| `status NAME` | Details of one session: folder, state, Claude process, conversation id, Remote Control link, permission mode, last prompt and last reply |
| `restore [NAME...]` | Bring back sessions lost to a reboot, as they were: tmux with Claude (resuming its conversation), or the tmux shell alone if Claude wasn't running. With `NAME`, also starts Claude again in an open session where it has exited |
| `restart NAME` | Exit Claude and start it again in the same conversation, with the current settings (permission mode, model, effort, Claude flags). Flags given to `add` after `--` and the profile are kept. Refused while Claude is working or a command it started still runs; `-f` restarts it anyway. `-p browser` also gives the session a browser |
| `history [COUNT]` | Past conversations, newest first: id, name, folder, last message, the session each is open in (`other`: a Claude not started by tclaude) and what it's about. Shows 20, `COUNT`, or `all` |
| `resume ID` | Open a past conversation in a new session, in the folder it belongs to. The first characters of the id are enough (at least 4). `-n NAME` names the session (default: the conversation's old name), `-p browser` gives it a browser, and flags after `--` go to `claude` |
| `save` | Save the state of every session now, e.g. right before a reboot. The service does it every 2 minutes |
| `config` | Change settings (see below) |
| `start` | Enable and (re)start the service `tclaude.service` |
| `stop` | Stop and disable the service. Sessions keep running |
| `-x` | Run the service in the foreground |
| `-U` | Update to the latest release |
| `-v`, `--version` | Show the version |
| `-h`, `--help` | Show help |

Session names may contain letters, digits, `-` and `_`, up to 32 characters.

`rm` keeps the conversation: `history` lists it and `resume` opens it again. Claude Code itself deletes conversations after 30 days; set `cleanupPeriodDays` in `~/.claude/settings.json` to keep them longer.

tclaude only ever touches tmux sessions it started itself (they are tagged), so your own tmux sessions are safe.

### Settings

`tclaude config` with no options asks for each setting; press Enter to keep the current value, or `-` to clear it. With options it changes only the settings given:

| Option | Setting |
|---|---|
| `-k TOKEN` | Telegram bot token from [@BotFather](https://t.me/BotFather). `-k -` reads it from stdin. It is checked with Telegram before it's saved |
| `-c CHAT` | Chat id the bot listens to and answers in |
| `-u IDS` | Only these Telegram user ids may use the bot, comma separated. Empty (default): anyone in the chat |
| `-b DIR` | Base folder, default your home folder |
| `-a FLAGS` | More Claude flags for new sessions, default none |

After these, `tclaude config` asks "Advanced settings? [y/N]". Each one can also be given as an option:

| Option | Setting |
|---|---|
| `--interval TIME` | How often the service saves the state of sessions, e.g. `30s`, `2m` (default `2m`, at least `10s`) |
| `--on-close forget\|keep` | A session whose tmux session you close yourself is forgotten, like `rm` (default), or kept in `ls` as `closed` until you `rm` it. A closed session is never restored on its own; `restore NAME` brings it back |
| `--restore-at-boot yes\|no` | Restore sessions when the service starts (default `yes`) |
| `--trust yes\|no` | Answer yes when Claude asks whether to trust a new folder (default `yes`). With `no`, answer it yourself in `tmux attach -t NAME` |
| `--link-wait TIME` | How long `add` waits for the Remote Control link (default `30s`) |
| `--permission-mode MODE` | Claude permission mode for new sessions: `auto` (default), `acceptEdits`, `manual`, `plan`, `dontAsk`, `bypassPermissions`, or `default` (Claude's own setting) |
| `--model MODEL` | Claude model for new sessions: an alias such as `opus`, `sonnet` or `fable`, or a full model name (default `opus`). `default` leaves it to Claude's own setting |
| `--effort LEVEL` | Effort level for new sessions: `low`, `medium` (default), `high`, `xhigh`, `max`, or `default` |
| `--notify EVENTS` | What the bot tells the chat about, comma separated: `restore` (sessions restored at boot, the default), `close` (a session was closed), `exit` (Claude exited but its tmux session is still open), or `none` |

Settings are saved in `~/.local/tclaude/conf/tclaude.conf` (mode 600). A running service is restarted with the new settings.

## Telegram bot

With a bot token and chat id set, the service answers these commands in that chat:

| Command | Description |
|---|---|
| `/add NAME [PATH] [-p PROFILE]` | Start a session; replies with the Remote Control link. `-p browser`: with a browser |
| `/rm NAME` | End a session |
| `/ls` | List sessions, with their conversation ids |
| `/status NAME` | Details of a session, with its last prompt and reply |
| `/restore [NAME]` | Bring back stopped sessions |
| `/restart [-f] NAME [-p PROFILE]` | Restart Claude with the current settings, in the same conversation. `-p browser`: also give it a browser |
| `/history [COUNT]` | Past conversations with their ids: 10, or up to 15 |
| `/resume ID [-n NAME] [-p PROFILE]` | Open a past conversation in a new session |
| `/save` | Save the state of every session now |
| `/help` | The list of commands |

For safety:
- Only the configured chat is answered, and only the allowed users if `-u` is set. Everything else is ignored and logged.
- From Telegram, only folders inside the base folder can be opened, and only conversations from there are listed and resumed.
- Flags can't be passed from Telegram: sessions get the configured Claude flags.
- Commands older than 10 minutes (e.g. sent while the machine was off) are ignored.

To set it up:
1. Create a bot with [@BotFather](https://t.me/BotFather). It gives you a token like `123456789:AAExample-Token`.
2. Send the bot a message, or add it to a group and post a message there.
3. Get the chat id:
   ```sh
   curl -s "https://api.telegram.org/bot<TOKEN>/getUpdates"
   ```
   Look for `"chat":{"id": ...}` in the response. Use a bot of its own for tclaude: two programs polling the same bot token get in each other's way.

## Browser profile

`tclaude add NAME [PATH] -p browser` (or `/add NAME [PATH] -p browser` in Telegram) starts a session that can use a web browser:

To give an existing session a browser, keeping its conversation: `tclaude restart NAME -p browser` (or `/restart NAME -p browser`).

- One Chromium is shared by all browser sessions, with its own profile in `~/.local/tclaude/browser/profile`. Sites you log in to there are logged in for every browser session.
- Each session gets its own window. Its first tab is titled `tclaude: NAME`.
- Claude drives the browser through the [Chrome DevTools MCP server](https://github.com/ChromeDevTools/chrome-devtools-mcp) (`chrome-devtools-mcp`, run with `npx`), attached to the browser's DevTools port on `127.0.0.1:9333`. Each session is told to use only its own window. The sessions still share one browser and could reach each other's tabs, so don't use a browser session for anything another session mustn't see.
- `rm` closes the session's window; removing the last browser session closes the browser. `restore` (and the service, after a reboot) brings the browser back with the session.
- The browser opens on your desktop, so it needs a desktop session (`DISPLAY`). It's not available over a plain SSH login.

Needs Chromium (or Google Chrome) and Node.js:

```sh
sudo apt-get install chromium nodejs npm
```

The DevTools port has no password: any program running on this machine can control that browser, including the sites logged in there. Set `TCLAUDE_BROWSER_PORT` to use a port other than 9333.

## How it works

- `add` creates a tmux session, types the `claude` command into its shell and waits up to 30 seconds for the Remote Control link. If Claude asks whether to trust the folder, tclaude answers yes, since you chose the folder.
- Each session's folder, flags, Claude conversation id and whether Claude is running are saved in `~/.local/tclaude/state/sessions.json`. The service saves them every 2 minutes (`--interval`), and `tclaude save` does it at once. The conversation id changes with `/clear`, for example.
- Closing a session yourself (exiting its tmux session) is the same as `rm`: tclaude forgets it (or keeps it as `closed`, see `--on-close`). Only sessions lost to a reboot are brought back. tclaude tells the two apart by the boot id it records each time it sees a session.
- When the service starts, e.g. at boot, it brings back every session lost to the reboot, in the state it was in: with Claude, resumed with `claude --resume <conversation id>`, or just the tmux shell if Claude wasn't running. It announces them in the chat.
- The service gets your shell's `PATH` when you run `tclaude start`, so it finds the same `claude`. Run `tclaude start` again if that changes.
- Stopping or restarting the service, or updating tclaude, doesn't stop the sessions.

## Update

```sh
sudo tclaude -U   # system-wide install; then each user runs: tclaude start
tclaude -U        # current-user install; the service is restarted automatically
```

## Uninstall

```sh
tclaude rm NAME                                   # for each session, see: tclaude ls
tclaude stop
rm -f ~/.config/systemd/user/tclaude.service && systemctl --user daemon-reload
rm -rf ~/.local/tclaude                           # settings and session records
sudo rm -rf /opt/tclaude /usr/local/bin/tclaude   # system-wide program
```

## License

[GPL-3.0-or-later](LICENSE)
