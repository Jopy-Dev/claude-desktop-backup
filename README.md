# Claude Desktop Backup Manager

Back up, restore and reset Claude Desktop and Claude Code on Windows from one menu, with optional private online backups on GitHub.

Created by Mark Jommer. [Apache License 2.0](LICENSE): copies, forks and rewrites must credit the creator ([NOTICE](NOTICE)). Unofficial tool: not affiliated with, endorsed by, or sponsored by Anthropic. "Claude" is a trademark of Anthropic, PBC.

## Quick start

1. Install PowerShell 7: `winget install --id Microsoft.PowerShell --exact`.
2. Quit Claude: right-click the Claude tray icon (bottom right), choose **Quit**. Close terminals that run `claude`.
3. Double-click `Claude-Backup-Manager.cmd` and choose an action.
4. Open Claude again. No restart is needed: Claude was closed while the script ran.

```text
  Claude Desktop Backup Manager 1.2.0
  ------------------------------------------------------------
  Last action Backup OK: 12-08-2026 11:55:29 AM UTC+08:00
  Backups: 3   Latest: claude-backup_20261208-115529_manual.zip (893.1 MB)
  Signed in on this PC: Claude Desktop yes, Claude Code CLI yes
  Online backups: 2 in <your-login>/claude-desktop-backup-files (private)
  ------------------------------------------------------------
  [1] Backup       [2] Restore      [3] Soft Reset   [4] Hard Reset
  [5] Upload       [6] Online setup [Q] Quit
```

## What each action does

| Action | What happens | Your login | Undo |
|---|---|---|---|
| Backup | Saves your settings, instructions, skills, add-ons and Claude Code conversations to a dated, verified zip in `backups\`. Changes nothing | Never saved in a backup | Not needed |
| Restore | Pick a backup (on this PC or online), then everything or only some parts, for example only `CLAUDE.md` or only skills. Parts you skip stay as they are | Kept exactly as it is now | Automatic `pre-restore` backup |
| Soft Reset | Claude becomes like a fresh install: no custom settings, instructions, add-ons or skills | You stay logged in | Automatic `pre-soft-reset` backup |
| Hard Reset | Same as Soft Reset, plus the 10 GB of app downloads and tool caches. First start may be slower | You log in again | Automatic `pre-hard-reset` backup |
| Upload | Copies backups to your private GitHub repository | Never uploaded | Delete the release on GitHub |
| Online setup | Checks your GitHub CLI sign-in and creates the private backup repository | Not touched | Not needed |

Both resets ask whether to keep your Claude Code sessions and Cowork tasks (default Yes), and show the full list of what is deleted and kept before anything changes. Nothing here touches your claude.ai chats and Projects (stored on Anthropic's servers) or your own project folders.

## Safety

- Every backup and restore checks every file with SHA-256. Every restore and reset makes a backup first.
- Backups never contain login data: a stolen backup cannot open your account. They do contain your conversations, so keep them private.
- Typed confirmation (`RESTORE`, `RESET`, `HARD RESET`) before anything is changed. Claude must be closed.
- Online backups go only to a private repository, through your own `gh` sign-in. The script never handles a token.

## Online backups (optional)

1. Install the GitHub CLI: `winget install --id GitHub.cli --exact`.
2. Sign in once in a terminal: `gh auth login`.
3. In the menu choose `6`. It creates the private repository `<your-login>/claude-desktop-backup-files`.

After that, Backup asks whether to upload, and Restore lists online backups next to local ones. Zips of 1900 MB or more are split into parts, because GitHub allows files under 2 GiB.

## Requirements

Windows 10 or 11, PowerShell 7.2 or later, free space of about 1.5x the backup size, and the GitHub CLI only for online backups.

## More details

[docs/DETAILS.md](docs/DETAILS.md) covers the command-line options, exactly what is backed up and left out, restore parts, the reset table, the online workflow, safety nets and known limits.

## License and credit

Apache License 2.0. If you share a copy, fork or rewrite, including one made with an AI assistant, keep [LICENSE](LICENSE), the file headers and [NOTICE](NOTICE), mark the files you changed, and add this line to your README:

```text
Based on Claude Desktop Backup Manager by Mark Jommer
(https://github.com/Jopy-Dev/claude-desktop-backup), licensed under Apache-2.0.
```

[AGENTS.md](AGENTS.md) repeats these rules for AI coding agents.
