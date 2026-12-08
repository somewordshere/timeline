# Chat Timeline

A date timeline that sits in a pane beside your Claude Code conversation. Every message you sent is listed, oldest at the top: each new day starts with its date, and under it every message has its time with its first words beneath.

```
━ 28 October
│ 19:10
│ claude plugin validate ./<plugin-folder>
│ 19:12
│ wait, who is the dev?
```

- **Click** a time to jump the chat to that message. Hovering a time shows `← go to message`.
- When a long chat has more messages than the pane has rows, neighbouring messages share a row.
- Run `/timeline` to open the pane again after you close it.

## Settings

Change them with `/timeline <setting> <value>`, or in a terminal session with `/plugin configure chat-timeline`. `/timeline settings` shows what is set now and `/timeline help` lists every choice.

| Setting | `/timeline` command | Choices | Default |
| - | - | - | - |
| Message preview | `/timeline preview on\|off\|hover` | below each time, hidden, or only in the hover card | below each time |
| Message size | `/timeline messages small\|medium\|large` | the preview's size | medium |
| Month names | `/timeline months full\|short` | October or Oct | full |
| Clock | `/timeline clock 24\|12` | 16:41 or 4:41 PM | 24-hour |
| Text size | `/timeline size normal\|large` | the dates' and times' size | normal |
| Hover card | `/timeline card on\|off` | a card with the full date under a hovered time | off |

## Requirements

- Claude Code, in the terminal or in the Claude desktop app's Code tab. It is a mod (a change to Claude Code's own interface), so it does nothing in claude.ai chat or Cowork.
- **Click-to-jump in the desktop app needs Windows.** The timeline itself works everywhere. In the terminal, a click scrolls Claude Code's own fullscreen transcript on any system. In the desktop app on macOS and Linux, a click says it could not find the message instead of scrolling.

## Install

```bash
/plugin marketplace add somewordshere/timeline
```

```bash
/plugin install chat-timeline@timeline-mods
```

Then run `/reload-plugins` or open a new session.

## What it reads, sends, runs and writes

### What it sends, and where

Nothing leaves your computer. The plugin makes no network requests, declares no hosts, and uses no MCP servers, connectors, credentials or API keys.

Only two things go anywhere outside the mod, and both stay on your computer:

- **To `hooks/jump.ps1`**, when you click a time in the desktop app on Windows: the first 50 or so characters of the message you clicked, and which of the messages that open with the same words it is (for example `2 3`, the 2nd of 3). They go to the script on standard input. The script uses them to find that message in the Claude window, and it does not save or send them anywhere.
- **To Claude Code's debug log**, only when such a click does not land and only if you started Claude Code with `--debug`: one line with the script's exit code and what it printed.

Of what it reads with `$.fs.read` (your session's transcript), the only part that goes anywhere is those opening words of the message you clicked. They go through `$.process.run`, which starts `jump.ps1` on this computer and gives it the words on standard input. `$.process.run` is the plugin's only way out, and it never reaches the network.

### Every call it makes

| Call | What it does | Where it reads or writes |
| - | - | - |
| `$.fs.read` | Reads the current session's transcript, 4 MiB at a time when it is larger | `<config folder>/projects/<project>/<session id>.jsonl`, on this computer |
| `$.fs.stat`, `$.fs.exists`, `$.fs.list` | Finds the transcript and its size | `<config folder>/projects/`, on this computer |
| `$.env.get` | Reads `CLAUDE_CONFIG_DIR`, `HOME` and `USERPROFILE`, to find the config folder | Environment variables |
| `$.process.run` | Starts `powershell -NoProfile -ExecutionPolicy Bypass -File jump.ps1` in the plugin's `hooks` folder when you click a time, and passes it the clicked message's opening words and which match it is on standard input | A program on this computer; the words leave the mod only to it |
| `$.config.set` | Saves one of the plugin's own six settings when you run `/timeline <setting> <value>` | Your Claude Code user settings |
| `$.ui.log` | Writes a line about a failed load or click | Claude Code's debug log, only with `--debug` |
| `$.ui.open`, `$.ui.resolve`, `$.ui.scroll`, `$.ui.toast` | Opens and draws the pane, scrolls the terminal transcript, says when a click could not find the message | Claude Code's own window |
| `$.command.register` | Adds `/timeline` | Claude Code's command list |
| `$.state.get`, `$.state.set` | Keeps the list of your messages' times and opening words for the session | Claude Code's memory, for the session |
| `$.session.id`, `$.session.cwd` | Finds which transcript is the current session's | Claude Code |

### What it reads

- The current session's transcript file under your Claude config folder (`CLAUDE_CONFIG_DIR`, or `~/.claude`), `projects/<project>/<session id>.jsonl`. It reads this to list your own messages with their times. A transcript over 4 MiB is read 4 MiB at a time, and only your own message lines are kept. It reads the environment variables `CLAUDE_CONFIG_DIR`, `HOME` and `USERPROFILE` only to find that folder, and it reads no other files.

### What it runs, and why

It starts one program: **`powershell -NoProfile -ExecutionPolicy Bypass -File jump.ps1`**, run from the plugin's own `hooks` folder, with those arguments always the same. It runs only on Windows, in the desktop app, when you click a time. It starts no other program, shell command or inline script.

Why: the desktop app gives mods no way to scroll its chat, so the plugin scrolls it through Windows UI Automation, the accessibility interface that screen readers use. `-ExecutionPolicy Bypass` lets the unsigned script that comes with the plugin run. `-NoProfile` keeps your PowerShell profile out of it.

What the script does: it works only on the Claude window. It finds your message by the label the chat gives it for screen readers ("You said: …", in whatever language the app is set to), looks through the messages the chat has already loaded, presses the chat's own "Load earlier messages" button only if the message is not among them (stopping once it appears), and scrolls that row into view. It sends no keystrokes, does not touch the clipboard, writes no files, and puts the chat back where it was if the message is not found.

### What it writes and changes

- **Files:** none.
- **Settings:** only its own six settings, `chat-timeline.clock`, `chat-timeline.monthNames`, `chat-timeline.textSize`, `chat-timeline.hoverCard`, `chat-timeline.preview` and `chat-timeline.messageSize`. Each is changed only when you run `/timeline <setting> <value>`, and Claude Code saves it in your user settings, just as `/plugin configure` does. The plugin changes no other configuration and sets no environment variables.
- **Session state:** the list of your messages' times and opening words, kept inside Claude Code for the session only.

### What it adds and hooks

- **Adds** one slash command, `/timeline`, and one pane, "Timeline". It adds no tools, agents or MCP servers.
- **Hooks:**
  - `session.start`: registers `/timeline`, reads the transcript, and opens the pane.
  - `command.run` for `/timeline` only: answers its own command and never sees any other command.
  - `session.append`: sees each message you send as it is stored, so it can join the timeline. The message is passed on unchanged, and nothing is blocked or rewritten.
  - `ui.render` on `UserMessage`: notes which on-screen row shows which of your messages, so a click finds it. It draws nothing and changes nothing.
  - `ui.render` on its own pane: draws the timeline.

## Files

| File | What it is |
| - | - |
| `hooks/register.tsx` | The mod: the pane, the `/timeline` command and its settings, reading the transcript |
| `hooks/jump.ps1` | The Windows script that scrolls the desktop chat |
| `types/index.d.ts` | The types of the plugin's state |
| `tests/timeline.test.ts` | Tests for the pane, the settings, transcript reading and the click |
| `.claude-plugin/icon.png` | The listing icon |

## License

MIT, see [LICENSE](LICENSE).
