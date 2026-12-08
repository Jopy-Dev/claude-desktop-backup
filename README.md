# Claude Desktop Backup Manager

These scripts back up, restore and reset the user data of Claude Desktop and Claude Code on Windows. They are for one Windows user and the Claude Desktop MSIX install. Every backup is a timestamped, verified zip, so the `backups\` folder keeps your history. Backups can also be stored online in a private GitHub repository.

Created by Mark Jommer. Licensed under the [Apache License 2.0](LICENSE); forks, copies and rewrites must credit the creator (see section 12 and [NOTICE](NOTICE)).

Unofficial tool: not affiliated with, endorsed by, or sponsored by Anthropic. "Claude" is a trademark of Anthropic, PBC.

## 1. What each action does

Think of Claude on your computer as a room full of your things: your settings, add-ons, saved conversations and your "logged-in" key.

### 1.1 Backup

Backup takes a full photo of the room.

- It copies everything Claude keeps on your computer into one zip file in the `backups` folder: your settings, instructions, skills, add-ons and past Claude Code conversations.
- It changes nothing in Claude.
- It checks the copy afterwards to make sure every file is complete and readable.
- Each backup gets the date and time in its name, so you build up a history and can go back to any of them.
- Close Claude before you run it, so nothing is in use while it copies.
- It never saves your login. If someone gets a backup file, they cannot use it to get into your account.
- Keep the backup files private anyway: they hold your instructions and your past Claude Code conversations.

### 1.2 Restore

Restore puts the room back exactly like an old photo.

- You pick one of your backups from a list (newest first), and Claude's files go back to how they were at that moment.
- You can bring back everything, or only some parts, for example only your instructions (`CLAUDE.md`) or only your skills. Parts you do not pick stay as they are now.
- Before it changes anything, it checks that the backup is not damaged.
- It also makes a fresh backup of how things are now, so a mistaken restore can be undone.
- It never changes your login: you stay logged in, or logged out, exactly as you are now. If you are logged out (for example after a Hard Reset), open Claude afterwards and log in.

### 1.3 Soft Reset

Soft Reset empties the room but keeps your key.

- Claude goes back to how it was the day you installed it: no custom settings, instructions, add-ons, skills or saved setups.
- You stay logged in. You do not type your email or password again.
- It asks whether to keep your Claude Code conversations and Cowork tasks. Answer Y (the default) to keep them. Answer N to clear them too.
- It makes a backup first, so you can always undo it with Restore.

### 1.4 Hard Reset

Hard Reset empties the room and throws away the key.

- It does the same as Soft Reset, and it also logs you out. When you open Claude again, you log in like on a new computer.
- It also deletes the large files Claude downloads by itself (about 10 GB). Claude downloads them again when it needs them, so the first start may be slower.
- It asks the same question about keeping your conversations. If you keep them, they show up again once you log back in to the same account.
- It makes a backup first, so you can undo it with Restore. Then log in again.

### 1.5 What none of them touch

- Your claude.ai chats and Projects in the browser. They are stored on Anthropic's servers.
- Your own project folders and code on your computer.

### 1.6 Online backups

You can also keep your backups online, in a private storage space on GitHub that only you can see. Then a backup survives even if your PC breaks, and you can restore it on another PC. Restore shows the backups on your PC and the online ones together. Section 11 explains the one-time setup.

### 1.7 Do I need to restart Claude afterwards?

No restart is needed, because Claude must already be closed. Backup, Restore, Soft Reset and Hard Reset check first and stop with "Claude is running. Close it first." if Claude is open.

Follow these steps every time:

1. Quit Claude: right-click the Claude icon in the system tray (bottom right) and choose **Quit**.
2. Run `Claude-Backup-Manager.cmd` and choose an action.
3. Open Claude again. It starts fresh and reads the new state.

| After | What you see when you open Claude |
|---|---|
| Backup | Nothing changed, everything as before |
| Restore | Your settings from the chosen backup, logged in or out exactly as before |
| Soft Reset | Like a new install, still logged in |
| Hard Reset | Like a new install, you log in again |

Two cases run while Claude is open:

- The reset preview (the list of what is deleted and kept) only reads files, so it works either way.
- `scripts\Backup-Claude.ps1 -AllowRunning` makes a quick copy while Claude is open. It is an expert option that the menu does not use, and it skips the files that Claude is using.

## 2. Requirements

| Item | Detail |
|---|---|
| Windows | Windows 10 or 11, the same Windows user that uses Claude |
| PowerShell | PowerShell 7.2 or later (`pwsh.exe`). Install: `winget install --id Microsoft.PowerShell --exact` |
| Free space | About 1.5x the size shown by the scan, on the drive that holds this folder |
| Claude | Closed before you back up, restore or reset (tray icon > Quit). Close terminals that run `claude` too |
| GitHub CLI (optional) | Only for online backups: `gh` signed in to your GitHub account. Install: `winget install --id GitHub.cli --exact`. See section 11 |

## 3. Start

Double-click `Claude-Backup-Manager.cmd`. The menu shows the current status and six actions:

```text
  Claude Desktop Backup Manager 1.2.0
  ------------------------------------------------------------
  Last action Backup OK: 12-08-2026 11:55:29 AM UTC+08:00
  Backups: 3   Latest: claude-backup_20261208-115529_manual.zip (893.1 MB)
  Signed in on this PC: Claude Desktop yes, Claude Code CLI yes
  Online backups: 2 in <your-login>/claude-desktop-backup-files (private)
  ------------------------------------------------------------

  [1] Backup       Save everything to a verified zip
  [2] Restore      Bring back a backup (makes a safety backup first)
  [3] Soft Reset   Everything except sign-in (you stay signed in)
  [4] Hard Reset   Everything, including sign-in (you sign in again)
  [5] Upload       Copy backups from this PC to your private GitHub repository
  [6] Online setup Check GitHub sign-in and create the private backup repository
  [Q] Quit
```

| Status line | Meaning |
|---|---|
| `Last action <Action> <RESULT>: <time>` | Newest entry of `backups\history.jsonl`, in this PC's time zone. Results: `OK`, `PARTIAL (see errors)`, `FAILED`. Cancelled actions and previews are not recorded |
| `Backups` | Number of zips in `backups\` and the newest one |
| `Signed in on this PC` | Whether sign-in files are present. It cannot tell whether the server has expired the session |
| `Online backups` | Number of backups in your private GitHub repository, or why online backups are not set up |
| `Claude is running` | Shown when Claude is open. Quit it before you choose an action |

To run one action without the menu:

```powershell
.\Claude-Backup-Manager.cmd -Action Backup
```

The values for `-Action` are `Backup`, `Restore`, `SoftReset`, `HardReset`, `Upload`, `OnlineSetup` and `Status`. `Claude-Backup-Manager.cmd -?` shows the help.

## 4. Files

| Path | Purpose |
|---|---|
| `Claude-Backup-Manager.cmd` | The only file you open. Starts the menu with PowerShell 7 |
| `scripts\ClaudeManager.ps1` | Menu and status line |
| `scripts\Backup-Claude.ps1` | Backup engine |
| `scripts\Restore-Claude.ps1` | Restore engine |
| `scripts\Reset-Claude.ps1` | Soft and hard reset engine |
| `scripts\ClaudeBackup.Common.ps1` | Shared code: folder list, zip writer, verification, JSON helpers |
| `scripts\ClaudeCloud.ps1` | Online backups: upload, list and download through the GitHub CLI |
| `LICENSE`, `NOTICE` | Apache License 2.0 and the attribution notice that copies must keep |
| `AGENTS.md` | Attribution and code facts for AI coding agents that read this repository |
| `cloud.json` (optional, not in git) | `{ "repo": "owner/name" }` to use a different private repository |
| `backups\claude-backup_<yyyyMMdd-HHmmss>_<label>.zip` | One backup. Contains `_manifest.json` with each file's size and SHA-256 |
| `backups\history.jsonl` | One line for each backup, restore and reset, with its result and time |

## 5. What is backed up

| Root id in the zip | Location | Content |
|---|---|---|
| `home-claude` | `%USERPROFILE%\.claude` | `CLAUDE.md`, `settings.json`, hooks, skills, agents, plugins, project memory and transcripts, `.credentials.json` |
| `home-claude-json` | `%USERPROFILE%\.claude.json*` | Claude Code global state: MCP servers, per-project settings, account metadata |
| `desktop-data@claude_<id>` | `%LOCALAPPDATA%\Claude-Data\claude_<id>` | Claude Desktop settings, extensions, MCP config, Cowork and Code sessions |
| `roaming-claude`, `roaming-claude-3p`, `local-claude-3p`, `local-claude-nest-3p` | `%APPDATA%\Claude*`, `%LOCALAPPDATA%\Claude*-3p` | Data-location marker and third-party-mode config |
| `local-claude-logs`, `claude-cli-cache` | `%LOCALAPPDATA%\Claude`, `%LOCALAPPDATA%\claude-cli-nodejs` | Logs and CLI cache. With `-Full` only |

These items are not backed up:

- Chromium caches (`Cache`, `Code Cache`, `GPUCache` and similar) and logs. `-Full` includes them.
- App-managed downloads: `vm_bundles` (the Cowork VM image, about 10 GB), `claude-code`, `claude-code-vm`. Claude downloads them again when they are missing.
- Folders that deny access to your own account. The backup lists them as warnings.
- The MSIX package folder `%LOCALAPPDATA%\Packages\Claude_<id>`. It holds caches of tools that ran inside Claude (trivy, Prisma, Playwright) and the Windows package registry, not Claude settings.
- Project folders and their `.claude\` subfolders in your repositories.

### 5.1 Login data is never backed up

A backup never contains your login, so a stolen backup cannot be used to get into your account. After a Hard Reset or on a new PC, you log in again.

| Left out of every backup | What it is |
|---|---|
| `%USERPROFILE%\.claude\.credentials.json` | Claude Code login, and logins of MCP tools (plain text) |
| `Claude-Data\claude_<id>\Local State` | Key that unlocks the Desktop app's saved login |
| `Cookies`, `Cookies-journal` (any folder in `Claude-Data`) | Website login sessions |
| `Claude-Data\claude_<id>\ant-device-registry.json`, `remote-control-state.json` | This PC's device and Remote Control registrations |
| `%USERPROFILE%\.claude\sessions\*.key`, `%USERPROFILE%\.claude\daemon\*.key` | Short-lived local keys of running Claude Code processes |

| Stored with login values removed | Values removed |
|---|---|
| `Claude-Data\claude_<id>\config.json` | `oauth:tokenCache`, `oauth:tokenCacheV2`, `lastKnownAccountUuid` |
| `%USERPROFILE%\.claude.json` (and its `.backup` / `.tmp` copies), `%USERPROFILE%\.claude\.claude.json`, `%USERPROFILE%\.claude\backups\.claude.json*` | `oauthAccount`, `primaryApiKey` |

A settings file that holds login values but cannot be read as JSON is left out of the backup and listed as a warning.

Backups still hold your instructions, settings and Claude Code conversations. Keep `backups\` private.

## 6. Backup

Menu option 1 asks for a label, then writes and checks the zip. After the zip is written, every file is read back and checked against its SHA-256. A zip that fails the check keeps its `.partial` name and is never used.

| Option of `scripts\Backup-Claude.ps1` | Effect |
|---|---|
| `-Label <text>` | Adds a name to the zip file name. Default `manual` |
| `-Full` | Also includes caches and logs |
| `-Keep <N>` | Keeps only the newest N backups. Default 0 keeps all |
| `-AllowRunning` | Backs up while Claude runs. Locked files are skipped and listed. Use only for a quick copy |
| `-List` | Lists the backups |
| `-Upload` | After the backup, uploads it to your private GitHub repository (section 11). The menu asks this question when online backups are set up |

## 7. Restore

Menu option 2 runs these steps:

1. Choose the backup (option 1): you pick it from a numbered list, newest first (Enter = newest). When online backups are set up, the list also shows the backups in your private GitHub repository, each marked `[this PC]`, `[online]` or `[this PC + online]`. An `[online]` backup is downloaded and checked first. The name shows the date, time and label, for example `claude-backup_20261208-115529_manual.zip`.
2. It checks every file in the zip (size and SHA-256). A damaged zip stops the restore before anything changes.
3. Choose what to restore (option 2): Enter or `A` restores everything. To restore only some parts, type their numbers separated by commas, for example `1,3`. See section 7.1.
4. It shows the plan and asks you to type `RESTORE`.
5. It makes a `pre-restore` backup of the current state, so you can undo the restore.
6. It restores the chosen parts. In Replace mode (the default), files of those parts that are not in the backup are deleted, so those parts match the backup. Parts you did not choose stay exactly as they are now.

Restore always keeps your current login state. It never touches the login files listed in section 5.1. In `config.json` and `.claude.json` it writes back your current login values, or leaves them out when you are logged out. If you are logged out, open Claude after the restore and log in. Backups made by version 1.0 or 1.1 of these scripts contained login files; restore ignores them.

| Option of `scripts\Restore-Claude.ps1` | Effect |
|---|---|
| `-BackupFile <name or path>`, `-Latest` | Selects the backup without the list. A name that is only online is downloaded first |
| `-NoOnline` | Lists only the backups on this PC; does not contact GitHub |
| `-Parts <names>` | Restores only these parts without the question, for example `-Parts Skills,Instructions`. Names: `All`, `Instructions`, `Settings`, `Skills`, `Plugins`, `Sessions`, `Desktop`, `Other` |
| `-Mode Merge` | Only adds or overwrites files. Deletes nothing |
| `-DryRun` | Shows the plan and changes nothing |
| `-ExtractTo <empty folder>` | Only checks the zip and extracts it to a folder so you can inspect it |
| `-Force`, `-NoSafetyBackup` | Skips the confirmation or the `pre-restore` backup. Not recommended. `-Force` without `-Parts` restores everything |

### 7.1 Restore parts

After you choose a backup, restore shows how many files of each part that backup holds:

```text
What do you want to restore from this backup?
  [A] Everything (default)
  [1] Instructions        3 files  CLAUDE.md
  [2] Settings           13 files  settings.json, hooks, Claude Code MCP servers and project settings (.claude.json)
  [3] Skills          17859 files  skills
  [4] Plugins         10938 files  plugins, agents, commands, output styles
  [5] Sessions         3141 files  Claude Code sessions, chat history, project memory, Cowork tasks
  [6] Desktop app       272 files  Desktop MCP servers, extensions, app preferences
  [7] Other              71 files  other Claude Code files (caches, stats, its own backups)
Enter A, or part numbers separated by commas, for example 1,3 (Q = quit)
```

| Part | Files it covers |
|---|---|
| Instructions | `%USERPROFILE%\.claude\CLAUDE.md` and its `.bak` copies |
| Settings | `%USERPROFILE%\.claude\settings*.json`, `hooks\`, `keybindings.json`, `.claude.json`; `%USERPROFILE%\.claude.json*` |
| Skills | `%USERPROFILE%\.claude\skills\` |
| Plugins | `%USERPROFILE%\.claude\plugins\`, `agents\`, `commands\`, `output-styles\` |
| Sessions | `%USERPROFILE%\.claude\projects\`, `file-history\`, `history.jsonl`, `todos\`, `plans\`; `Claude-Data\claude_<id>\claude-code-sessions\`, `local-agent-mode-sessions\`, `git-worktrees.json`, `side-session-notes\` |
| Desktop app | Everything else in `Claude-Data\claude_<id>`, plus `%APPDATA%\Claude*` and the other Claude folders in section 5 |
| Other | Everything else in `%USERPROFILE%\.claude` |

Every file belongs to exactly one part, so choosing all seven parts is the same as choosing everything. The file counts in the example are from one real profile and differ on your PC.

## 8. Soft Reset and Hard Reset

Menu options 3 and 4 run these steps:

1. Soft Reset only: it asks whether to also delete the app downloads (`-PurgeRuntime`, about 10 GB, downloaded again later). The default is No. Hard Reset always deletes them.
2. They ask whether to keep your Claude Code sessions and Cowork tasks (`-KeepSessions`). The default is Yes. See section 8.1.
3. They show the full list of what is deleted, kept and trimmed, and the folders that have DENY permissions. Nothing changes yet.
4. They ask you to continue, then to type `RESET` (Soft) or `HARD RESET` (Hard).
5. They remove the DENY permissions from locked folders in the Claude data folders, and scan again until none is left. You own these folders, so no administrator rights are needed. The original permissions (SDDL) are recorded in `backups\history.jsonl`.
6. They make and check a `pre-soft-reset` or `pre-hard-reset` backup, which now includes the unlocked folders. If that backup skips any locked file, the reset stops and deletes nothing.
7. They delete the items.

| Item | Soft Reset | Hard Reset |
|---|---|---|
| `CLAUDE.md`, settings, hooks, skills, plugins, agents, project memory, transcripts | Deleted | Deleted |
| Desktop MCP config, extensions, Cowork and Code sessions, caches, logs | Deleted | Deleted |
| `%USERPROFILE%\.claude\.credentials.json` (Claude Code CLI sign-in) | Kept | Deleted |
| `%USERPROFILE%\.claude.json`, `%USERPROFILE%\.claude\.claude.json` | Trimmed to account, onboarding and migration keys | Deleted |
| `Claude-Data\claude_<id>\config.json`, `Local State`, `Network\` (Desktop sign-in) | Kept | Deleted |
| Folders with DENY permissions (for example in `.claude\projects`) | Unlocked, backed up, deleted | Unlocked, backed up, deleted |
| `Claude-Data\claude_<id>\vm_bundles`, `claude-code`, `claude-code-vm` (app downloads) | Kept unless you chose to delete them | Deleted |
| `%LOCALAPPDATA%\Packages\Claude_<id>\LocalCache` (caches of tools that ran inside Claude: trivy, Prisma, Playwright, node-gyp) | Kept | Deleted, not backed up (downloaded again) |
| `%LOCALAPPDATA%\Packages\Claude_<id>` Windows folders (`Settings`, `SystemAppData`, `AC`) | Kept | Kept |
| `%APPDATA%\Claude\.user-data-left.claude_<id>` (0-byte data-location marker) | Kept | Kept |

Notes:

- Soft Reset: the Desktop window size, theme and language are stored in `config.json` beside the sign-in tokens. The Soft Reset keeps that file whole, so those three settings stay as they are.
- Hard Reset removes the sign-in from this PC. Ending the session on Anthropic's servers is up to you.
- Both resets keep the data-location marker. It is not your data: it tells the app where its data folder is, and the effect of deleting it is not documented.
- To undo either reset, choose Restore and pick the `pre-soft-reset` or `pre-hard-reset` backup. After a Hard Reset, log in again.

### 8.1 Keep sessions

Claude Code sessions and Cowork tasks are stored only on this PC. Cloud sessions and claude.ai chats are stored on Anthropic's servers, and no reset changes them. With Keep sessions, both resets keep these items:

| Item | Content |
|---|---|
| `%USERPROFILE%\.claude\projects\` | Session transcripts (`<id>.jsonl`) and per-project memory. A DENY-locked folder inside it is unlocked and kept |
| `%USERPROFILE%\.claude\file-history\` | File checkpoints used to rewind a session |
| `Claude-Data\claude_<id>\claude-code-sessions\` | Code tab sidebar entries (title, folder, model), stored per account |
| `Claude-Data\claude_<id>\local-agent-mode-sessions\` | Cowork tasks |
| `Claude-Data\claude_<id>\git-worktrees.json` | Which session uses which git worktree |
| `Claude-Data\claude_<id>\side-session-notes\` | Notes passed between linked sessions |

After a Hard Reset with Keep sessions, the sessions appear again once you sign in to the same account. Per-project Claude Code settings in `.claude.json` (trust, allowed tools, project MCP servers) are still reset, so Claude Code may ask you to trust a folder again.

## 9. Known limits

| Limit | Detail |
|---|---|
| Storage layout | Verified 2026-12 with Claude Desktop 18.35363.2.0 (MSIX). Anthropic does not document this layout, and a later version can move files. After each Claude update, check the reset preview list before you confirm |
| Login | Backups never contain login data. After a Hard Reset, or when you restore on a new PC, you log in again |
| Access-denied folders | Backup and restore skip a folder whose permissions deny your account, and list it as a warning. Both resets remove its DENY permissions first. A folder you do not own cannot be unlocked without administrator rights; the reset then reports it and leaves it |
| Server-side data | Chats, Projects and account settings on claude.ai are stored on the server. A local reset does not change them |
| Exit codes | 0 = success, 1 = failure, 2 = cancelled. See section 10.7 |

## 10. How the scripts work

### 10.1 Structure

Section 4 describes each file. They call each other like this:

```text
Claude-Backup-Manager.cmd
  └─ ClaudeManager.ps1 (menu + status)
       ├─ [1] Backup-Claude.ps1  ─┐
       ├─ [2] Restore-Claude.ps1 ─┼─ all use ClaudeBackup.Common.ps1
       ├─ [3] Reset-Claude.ps1 -Type Soft ─┤
       ├─ [4] Reset-Claude.ps1 -Type Hard ─┤
       └─ [5] [6] online backups ──────────┘  (ClaudeCloud.ps1, loaded by ClaudeBackup.Common.ps1)
```

`ClaudeBackup.Common.ps1` holds the shared code: the list of Claude folders, the zip writer, the checker, login-value removal, DENY unlock and the history log.

### 10.2 Start-up

1. The `.cmd` looks for PowerShell 7. If it is missing, it shows the install command and stops. When something fails after a double-click, the window stays open so you can read the error.
2. The menu reads `backups\history.jsonl` and shows `Last action <Action> <RESULT>: <date time UTC+08:00>`.
3. It also shows how many backups exist, whether you are logged in on this PC, and a warning if Claude is still running.
4. You pick 1 to 4, or Q to quit. After each action you return to the menu with the updated status.

### 10.3 Backup workflow

1. Check: Claude must be closed; otherwise it stops.
2. Scan the Claude folders on your PC. It skips:
   - caches and logs
   - the 10 GB of app downloads
   - all login files
   - DENY-locked folders, which it lists as a warning
3. Space check: it stops if the drive does not have enough free space.
4. Write `claude-backup_<date-time>_<label>.zip.partial`:
   - Files are copied one by one, and each gets a SHA-256 fingerprint.
   - Settings files that hold login values are saved with those values removed.
5. Manifest: a `_manifest.json` inside the zip lists every file with its size and fingerprint.
6. Verify: the zip is reopened and every file is checked against its fingerprint. If any check fails, the file stays `.partial` and is never used.
7. Finish: it renames the file to `.zip` and writes a history line, which updates the status.

### 10.4 Restore workflow

1. Choose the backup from the numbered list (Enter = newest).
2. Verify every file in the zip. If the backup is damaged, it stops before changing anything.
3. Choose what to restore: everything (Enter or `A`), or some parts by number (section 7.1).
4. Check: Claude must be closed.
5. Plan: it shows how many files will be written and deleted for each Claude folder, counting only the chosen parts. These are never touched:
   - your current login files
   - files that were locked when the backup was made
   - DENY-locked folders
   - parts you did not choose
6. Confirm: you type `RESTORE`.
7. Safety copy: it makes a `pre-restore` backup of the current state, so the restore itself can be undone.
8. Remember your current login values.
9. Apply:
   - It deletes extra files of the chosen parts so they match the backup.
   - It writes the backup's files of the chosen parts.
   - It puts your current login values back in, or leaves them out if you are logged out.
   - It removes empty folders: all of them for a full restore, only the ones its own deletions emptied for a partial restore.
10. Finish: it writes a history line that records the chosen parts.

### 10.5 Soft Reset and Hard Reset workflow

1. Questions (menu):
   - Soft Reset only: "Also delete app downloads?" (default No).
   - Both: "Keep Claude Code sessions and Cowork tasks?" (default Yes).
   - Both: "Show the preview first?" (default Yes).
2. Check: Claude must be closed. The preview runs either way.
3. Plan: each item is marked KEEP, TRIM (keeps only the account keys) or DELETE:

| Item | Soft | Hard |
|---|---|---|
| Settings, `CLAUDE.md`, hooks, skills, plugins, MCP, extensions, caches, logs | DELETE | DELETE |
| Login | KEEP | DELETE |
| `.claude.json` | TRIM | DELETE |
| App downloads (10 GB) | KEEP (unless you chose to delete them) | DELETE |
| Tool caches in the Claude package folder | KEEP | DELETE |
| Sessions and Cowork tasks | KEEP if you said Y | KEEP if you said Y |
| Data-location marker | KEEP | KEEP |

4. Preview: it shows the full list and the DENY-locked folders, each marked `[deleted]` or `[kept: inside a kept item]`.
5. Confirm: you type `RESET` (Soft) or `HARD RESET` (Hard).
6. Unlock: it removes DENY permissions from locked folders and records the original permissions in the history.
7. Safety copy: it makes a `pre-soft-reset` or `pre-hard-reset` backup. If any file could not be read, it stops and deletes nothing.
8. Apply: it deletes the DELETE items and trims the TRIM items.
9. Check: it confirms that every KEEP item is still there.
10. Finish: it writes a history line and tells you how to undo.

### 10.6 Safety nets

| Net | Protects against |
|---|---|
| Claude must be closed | Copying or deleting files that Claude is using |
| Typed confirmation (`RESTORE`, `RESET`, `HARD RESET`) | Accidental clicks |
| Automatic backup before every restore and reset | Losing anything: every change can be undone |
| Fingerprint check after backup and before restore | Damaged or incomplete zips |
| No login in any backup | A stolen backup being used to get into your account |
| Restore never touches the current login | Being logged out by a restore |
| History log and status line | Not knowing what ran last and whether it worked |
| Online: private repository only, SHA-256 check on download | A backup going to a public place, or a corrupted download |

### 10.7 Results

| Exit code | Status line | Meaning |
|---|---|---|
| 0 | `OK` | Done |
| 1 | `FAILED` or `PARTIAL (see errors)` | Stopped, or finished with errors shown on screen |
| 2 | Not recorded | You cancelled; nothing changed |

## 11. Online backups (GitHub)

### 11.1 How it works

| Item | Detail |
|---|---|
| Storage | A private GitHub repository, by default `<your GitHub login>/claude-desktop-backup-files`. Each backup is one GitHub Release with the zip attached |
| Sign-in | The GitHub CLI (`gh`) and its own sign-in. This tool never reads, stores or asks for a GitHub password or token |
| Private only | Every online action checks that the repository is private. A public repository is refused |
| Large backups | GitHub allows files under 2 GiB in a release. A zip of 1900 MB or more is split into parts (`.001`, `.002`, ...) and joined again on download |
| Integrity | The upload records the zip's SHA-256 in the release notes. The download checks it, and restore then checks every file in the zip |
| Other repository | Create `cloud.json` next to `Claude-Backup-Manager.cmd` with `{ "repo": "owner/name" }` |

GitHub limits (docs.github.com, "About releases", verified 2026-12): each file in a release must be under 2 GiB, a release can hold up to 1000 files, and there is no limit on the total size of a release or on bandwidth.

### 11.2 One-time setup

1. Install the GitHub CLI: `winget install --id GitHub.cli --exact`.
2. Sign in once in a terminal: `gh auth login`. You type your GitHub details there yourself.
3. Open the menu and choose `6` (Online setup). It checks the sign-in and offers to create the private repository.
4. The status line then shows `Online backups: 0 in <your-login>/claude-desktop-backup-files (private)`.

### 11.3 Daily use

| Task | How |
|---|---|
| Back up and upload | Menu `1`, answer Y to "Also upload it to your private GitHub repository?" |
| Upload older backups | Menu `5`, pick numbers or `A` for all backups that are not online yet |
| Restore from online | Menu `2`, pick a backup marked `[online]`. It is downloaded into `backups\` first |
| Delete an online backup | On GitHub: open the repository, Releases, delete the release and its tag |

### 11.4 Privacy

Backups never contain your login (section 5.1). They do contain your instructions, settings, project memory and Claude Code conversations. Conversations can include anything you or Claude typed or read during a session, such as file contents or keys you pasted. A private repository is visible only to you and to the people you invite, but it is stored on GitHub's servers. Upload only what you are comfortable storing there.

### 11.5 Parts of the online workflow

| Piece | Role |
|---|---|
| GitHub CLI (`gh`) | Talks to GitHub with your own sign-in. The script never sees a password or token |
| Private repository `<your-login>/claude-desktop-backup-files` | Online storage. Each backup is one GitHub Release with the zip attached |
| `scripts\ClaudeCloud.ps1` | Online functions: check, set up, upload, list, download |
| `cloud.json` (optional) | `{ "repo": "owner/name" }` to use another repository |
| `backups\history.jsonl` | Records `Upload`, `Download` and `Online setup` results for the status line |

```text
This PC (backups\*.zip)  ──upload──►  private GitHub repository (Releases)
                         ◄─download─
```

### 11.6 Readiness check

This check runs before every online action:

1. Is `gh` installed? If not: "GitHub CLI (gh) is not installed".
2. Is `gh` signed in? If not: "not signed in to GitHub CLI (run: gh auth login)".
3. Which repository? `cloud.json` if it exists, otherwise `<your GitHub login>/claude-desktop-backup-files`.
4. Does the repository exist? If not: "not found (menu option 6 creates it)".
5. Is it private? If not, every online action is refused. Backups never go to a public repository.

The menu status line shows the result, for example `Online backups: 2 in <your-login>/claude-desktop-backup-files (private)`, or the reason it is not ready.

### 11.7 Setup workflow (menu 6)

1. If `gh` is missing, it shows `winget install --id GitHub.cli --exact`.
2. If `gh` is not signed in, it tells you to run `gh auth login` in a terminal. You type your GitHub details there yourself.
3. If the repository is missing, it asks "Create the PRIVATE GitHub repository ...? [Y/n]".
4. It creates the repository as private, with a README, because GitHub needs at least one commit before it can hold releases.
5. It runs the readiness check again and records `Online setup OK`.

### 11.8 Upload workflow

Start it from menu `1` (Backup, answer Y to the upload question) or from menu `5` (pick older backups, or `A` for all).

1. Run the readiness check.
2. Check the file name. Only zips made by this tool are accepted (`claude-backup_<date-time>_<label>.zip`).
3. If a release with that name exists, report "already online" and skip.
4. Compute the zip's SHA-256 fingerprint and size.
5. Split if needed: a zip of 1900 MB or more is cut into `.001`, `.002`, ... parts in a temporary folder, because GitHub allows files under 2 GiB.
6. Create the release: the tag and title are the zip name, the files are attached, and the release notes record `sha256`, `size` and `parts`.
7. Check after upload: read the release back from GitHub and confirm the total size and number of parts. A mismatch is reported as an incomplete online copy.
8. Delete the temporary parts and record `Upload OK`.

If the upload fails after a backup, the backup stays safe on this PC and the status line shows `Upload FAILED`.

### 11.9 Listing

Restore, menu `5` and the status line read the releases whose name starts with `claude-backup_`, with each one's size, number of parts and recorded fingerprint, newest first.

### 11.10 Restore from online (menu 2)

1. The backup list combines this PC and the private repository:

```text
  [ 1] claude-backup_20261210-091500_manual.zip  (893.1 MB)  [this PC + online]
  [ 2] claude-backup_20261209-180200_manual.zip  (891.7 MB)  [online]
  [ 3] claude-backup_20261208-115529_test.zip    (890.4 MB)  [this PC]
```

2. A `[this PC]` or `[this PC + online]` choice uses the zip on this PC. Nothing is downloaded.
3. An `[online]` choice is downloaded first:
   - It checks that the drive has enough free space.
   - It downloads all parts into a temporary folder.
   - It checks the number of parts and joins them into one zip.
   - It compares the SHA-256 fingerprint with the one recorded at upload. On a mismatch it stops: "Nothing was restored."
   - It moves the zip into `backups\` and records `Download OK`.
4. The normal restore continues (section 7): check every file in the zip, choose everything or some parts, type `RESTORE`, make the safety backup, apply.

### 11.11 Online safety summary

| Risk | Protection |
|---|---|
| A backup ends up in a public place | The repository must be private; checked before every action |
| GitHub sign-in exposed | `gh` handles the sign-in; the script never reads a token |
| Account login inside a backup | Backups never contain login data (section 5.1) |
| Broken or partial upload | Size and number of parts are checked after the upload |
| Corrupted download | Fingerprint check before the zip is used, then every file in the zip is checked |
| Files above GitHub's 2 GiB limit | Split into 1900 MB parts and joined on download |
| Uploading the same backup twice | A backup that is already online is skipped |

### 11.12 Where online backups live

| Item | Location |
|---|---|
| Backups on this PC | `backups\` next to `Claude-Backup-Manager.cmd` |
| Online backups | `https://github.com/<your-login>/claude-desktop-backup-files`, Releases page |
| Delete an online backup | On GitHub: Releases, delete the release and its tag |

## 12. License and credit

This project is created by Mark Jommer and licensed under the [Apache License 2.0](LICENSE).

You may use, change and share it, including commercially, if you keep the credit:

| Requirement | Where it comes from |
|---|---|
| Ship a copy of `LICENSE` with your copy or fork | Apache-2.0 Section 4(a) |
| Mark the files you changed | Apache-2.0 Section 4(b) |
| Keep the copyright and license header in every source file | Apache-2.0 Section 4(c) |
| Ship a readable copy of [NOTICE](NOTICE), which credits Mark Jommer as the creator | Apache-2.0 Section 4(d) |

These rules apply however a copy is made: forked, copied, rewritten, translated to another language, or produced by an AI coding agent or assistant from this repository. [AGENTS.md](AGENTS.md) repeats them for AI agents.

Credit line for your README:

```text
Based on Claude Desktop Backup Manager by Mark Jommer
(https://github.com/Jopy-Dev/claude-desktop-backup), licensed under Apache-2.0.
```
