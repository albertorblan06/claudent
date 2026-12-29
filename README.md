<h1 align="center">Clauden't</h1>

<p align="center"><b>Lock Claude while you study. Someone else holds the key.</b></p>

<p align="center">
  <a href="https://github.com/albertorblan06/claudent/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/albertorblan06/claudent/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="macOS and Linux" src="https://img.shields.io/badge/platform-macOS%20%7C%20Linux-lightgrey.svg">
  <a href="https://albertorblan06.github.io/claudent/"><img alt="Website" src="https://img.shields.io/badge/website-claudent-orange.svg"></a>
</p>

`claudent` (Clauden't) blocks Claude Code and Claude Desktop with a random password that you
never see. You send it to a friend, delete your message, and Claude stays locked until they
send it back or the time runs out.

```console
$ claudent lock 3h
The password is in your clipboard. You will not see it again.

  1. Paste it in a chat with someone you trust and send it.
  2. Delete the message for yourself.
  3. Press Enter to lock Claude for 180 minutes (Ctrl-C to cancel).

Locked until 18:30. Good luck studying.

$ claude -p "one quick question"
UserPromptSubmit operation blocked by hook:
claudent: Claude is locked until 18:30. Go study.
```

## Why

Willpower is weakest exactly when a tool is one keystroke away. A blocker you can switch off
yourself does not help. Moving the key to another person adds the one thing impulses cannot
survive: having to ask.

## Install

```bash
git clone https://github.com/albertorblan06/claudent.git
cd claudent
./install.sh
```

One Bash script, no runtime dependencies on macOS. Linux also needs systemd and `wl-clipboard`,
`xclip` or `xsel`.

## Usage

| Command | What it does |
| --- | --- |
| `claudent lock [duration]` | Lock for `1m` to `24h`. Default `8h`. |
| `claudent unlock` | Ask for the password (hidden input) and unlock. |
| `claudent status` | Show whether Claude is locked and for how long. |
| `claudent uninstall` | Remove claudent. Refused while locked. |

Try it first with `claudent lock 1m`.

## How it works

```mermaid
flowchart LR
    L[claudent lock] --> P[Password to clipboard] --> F[Your friend]
    L --> H[Managed hook<br>root-owned]
    L --> W[Watcher<br>launchd / systemd]
    H -->|rejects prompts and tool calls| C[Claude Code]
    W -->|closes| D[Claude Desktop]
```

- **Claude Code** (terminal, IDE extensions, the desktop Code tab): a
  [managed settings](https://code.claude.com/docs/en/managed-settings) hook rejects every prompt
  and tool call. It lives in `managed-settings.d/claudent.json`, so your own settings are never touched.
- **Claude Desktop**: a small root service closes the app while the lock lasts.
- **Password**: 40 random letters and digits. Only its SHA-256 hash is stored.
- **Expiry**: both parts check the clock themselves, so a lost password never locks you out forever.

## What it does not do

claudent stops impulses, not a determined administrator.

- With `sudo` you can delete the lock files (see below).
- Nothing stops you from saving the password before sending it.
- claude.ai in a browser, the mobile apps and cloud sessions are not blocked.
- Settings that your organization delivers from its servers take priority over local managed
  settings, so the hook may be ignored on such accounts.
- On macOS the password is flagged as concealed for clipboard managers, but a manager can ignore the flag.
- On Linux, clipboard managers (Klipper, GPaste and others) may keep the password. Clear their history.
- Only Claude Desktop installed in an Applications folder (macOS) or from the official package (Linux) is closed.
- Linux desktop blocking is tested against a stand-in process, not the real app.

## Emergency recovery

If something breaks and you need Claude back before the expiry:

```bash
# macOS
sudo launchctl bootout system/dev.claudent.watcher
sudo rm -f /etc/claudent.lock /Library/LaunchDaemons/dev.claudent.watcher.plist \
  "/Library/Application Support/ClaudeCode/managed-settings.d/claudent.json"

# Linux
sudo systemctl disable --now claudent.service
sudo rm -f /etc/claudent.lock /etc/systemd/system/claudent.service \
  /etc/claude-code/managed-settings.d/claudent.json
```

## FAQ

**Can I skip it with `--bare`, `--safe-mode` or `disableAllHooks`?**
No. Managed hooks still ran with all of them on Claude Code 2.1.358.

**Does it survive a reboot?** Yes, until the expiry.

**Why does it need sudo?** So that undoing the lock takes a deliberate act.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Security reports: [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE). This is an independent project, not affiliated with or endorsed by Anthropic.
