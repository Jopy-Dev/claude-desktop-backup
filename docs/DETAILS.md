# Claude Desktop Backup Manager: details

Technical reference. Start with the [README](../README.md).

## 1. Menu status and command line

| Status line | Meaning |
|---|---|
| `Last action <Action> <RESULT>: <time>` | Newest entry of `backups\history.jsonl`, in this PC's time zone. Results: `OK`, `PARTIAL (see errors)`, `FAILED`. Cancelled actions and previews are not recorded |
| `Backups` | Number of zips in `backups\` and the newest one |
| `Signed in on this PC` | Whether sign-in files are present. It cannot tell whether the server has expired the session |
| `Online backups` | Number of backups in your private GitHub repository, or why online backups are not set up |
| `Claude is running` | Shown when Claude is open. Quit it before you choose an action |

Run one action without the menu: `.\Claude-Backup-Manager.cmd -Action Backup`. Values: `Backup`, `Restore`, `SoftReset`, `HardReset`, `Upload`, `OnlineSetup`, `Status`. `Claude-Backup-Manager.cmd -?` shows the help.

Exit codes: 0 = done (`OK`), 1 = stopped or finished with errors (`FAILED` or `PARTIAL`), 2 = you cancelled; nothing changed (not recorded).

## 2. Files

| Path | Purpose |
|---|---|
| `Claude-Backup-Manager.cmd` | The only file you open. Starts the menu with PowerShell 7. When something fails after a double-click, the window stays open |
| `scripts\ClaudeManager.ps1` | Menu and status line |
| `scripts\Backup-Claude.ps1` | Backup engine |
| `scripts\Restore-Claude.ps1` | Restore engine |
| `scripts\Reset-Claude.ps1` | Soft and hard reset engine |
| `scripts\ClaudeBackup.Common.ps1` | Shared code: folder list, zip writer, verification, login-value removal, DENY unlock, history log |
| `scripts\ClaudeCloud.ps1` | Online backups: check, set up, upload, list, download through the GitHub CLI |
| `LICENSE`, `NOTICE` | Apache License 2.0 and the attribution notice that copies must keep |
| `AGENTS.md` | Attribution and code facts for AI coding agents |
| `cloud.json` (optional, not in git) | `{ "repo": "owner/name" }` to use a different private repository |
| `backups\claude-backup_<yyyyMMdd-HHmmss>_<label>.zip` | One backup. Contains `_manifest.json` with each file's size and SHA-256 |
| `backups\history.jsonl` | One line per backup, restore, reset, upload, download and online setup, with its result and time |

```text
Claude-Backup-Manager.cmd
  └─ ClaudeManager.ps1 (menu + status)
       ├─ [1] Backup-Claude.ps1  ─┐
       ├─ [2] Restore-Claude.ps1 ─┼─ all use ClaudeBackup.Common.ps1
       ├─ [3] Reset-Claude.ps1 -Type Soft ─┤
       ├─ [4] Reset-Claude.ps1 -Type Hard ─┤
       └─ [5] [6] online backups ──────────┘  (ClaudeCloud.ps1, loaded by ClaudeBackup.Common.ps1)
```

## 3. What is backed up

| Root id in the zip | Location | Content |
|---|---|---|
| `home-claude` | `%USERPROFILE%\.claude` | `CLAUDE.md`, `settings.json`, hooks, skills, agents, plugins, project memory and transcripts |
| `home-claude-json` | `%USERPROFILE%\.claude.json*` | Claude Code global state: MCP servers, per-project settings |
| `desktop-data@claude_<id>` | `%LOCALAPPDATA%\Claude-Data\claude_<id>` | Claude Desktop settings, extensions, MCP config, Cowork and Code sessions |
| `roaming-claude`, `roaming-claude-3p`, `local-claude-3p`, `local-claude-nest-3p` | `%APPDATA%\Claude*`, `%LOCALAPPDATA%\Claude*-3p` | Data-location marker and third-party-mode config |
| `local-claude-logs`, `claude-cli-cache` | `%LOCALAPPDATA%\Claude`, `%LOCALAPPDATA%\claude-cli-nodejs` | Logs and CLI cache. With `-Full` only |

Not backed up:

- Chromium caches (`Cache`, `Code Cache`, `GPUCache` and similar) and logs. `-Full` includes them.
- App-managed downloads: `vm_bundles` (the Cowork VM image, about 10 GB), `claude-code`, `claude-code-vm`. Claude downloads them again.
- Folders that deny access to your own account. The backup lists them as warnings.
- The MSIX package folder `%LOCALAPPDATA%\Packages\Claude_<id>`: caches of tools that ran inside Claude (trivy, Prisma, Playwright) and the Windows package registry, not Claude settings.
- Project folders and their `.claude\` subfolders in your repositories.

### 3.1 Login data is never backed up

A stolen backup cannot be used to get into your account. After a Hard Reset or on a new PC, you log in again.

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

A settings file that holds login values but cannot be read as JSON is left out and listed as a warning. Backups still hold your instructions, settings and Claude Code conversations: keep `backups\` private.

## 4. Backup

Workflow:

1. Claude must be closed; otherwise it stops.
2. Scan the folders in section 3. Skip caches, logs, app downloads, login files and DENY-locked folders (listed as a warning).
3. Stop if the drive does not have enough free space.
4. Write `claude-backup_<date-time>_<label>.zip.partial`: each file gets a SHA-256 fingerprint; login values are removed from settings files.
5. Write `_manifest.json` (every file with size and fingerprint) into the zip.
6. Reopen the zip and check every file. On any failure the file stays `.partial` and is never used.
7. Rename to `.zip`, record a history line.

| Option of `scripts\Backup-Claude.ps1` | Effect |
|---|---|
| `-Label <text>` | Adds a name to the zip file name. Default `manual` |
| `-Full` | Also includes caches and logs |
| `-Keep <N>` | Keeps only the newest N backups. Default 0 keeps all |
| `-AllowRunning` | Backs up while Claude runs. Locked files are skipped and listed. Expert option; the menu does not use it |
| `-List` | Lists the backups |
| `-Upload` | After the backup, uploads it to your private GitHub repository (section 7). The menu asks this when online backups are set up |

## 5. Restore

Workflow:

1. Choose the backup from a numbered list, newest first (Enter = newest). With online backups set up, the list also shows online ones, marked `[this PC]`, `[online]` or `[this PC + online]`. An `[online]` backup is downloaded and checked first (section 7.5).
2. Check every file in the zip (size and SHA-256). A damaged zip stops the restore before anything changes.
3. Choose what to restore: Enter or `A` for everything, or part numbers such as `1,3` (section 5.1).
4. Claude must be closed.
5. Show the plan: files written and deleted per Claude folder, counting only the chosen parts. Never touched: current login files, files that were locked during the backup, DENY-locked folders, parts you did not choose.
6. You type `RESTORE`.
7. Make a `pre-restore` backup of the current state, so the restore can be undone.
8. Apply: delete extra files of the chosen parts (Replace mode), write the backup's files, put your current login values back in (or leave them out when you are logged out), remove empty folders (all of them for a full restore; only the ones its own deletions emptied for a partial restore).
9. Record a history line with the chosen parts.

Restore always keeps your current login state. If you are logged out, open Claude afterwards and log in. Backups made by version 1.0 or 1.1 contained login files; restore ignores them.

| Option of `scripts\Restore-Claude.ps1` | Effect |
|---|---|
| `-BackupFile <name or path>`, `-Latest` | Selects the backup without the list. A name that is only online is downloaded first |
| `-NoOnline` | Lists only the backups on this PC; does not contact GitHub |
| `-Parts <names>` | Restores only these parts without the question, for example `-Parts Skills,Instructions`. Names: `All`, `Instructions`, `Settings`, `Skills`, `Plugins`, `Sessions`, `Desktop`, `Other` |
| `-Mode Merge` | Only adds or overwrites files. Deletes nothing |
| `-DryRun` | Shows the plan and changes nothing |
| `-ExtractTo <empty folder>` | Only checks the zip and extracts it to a folder for inspection |
| `-Force`, `-NoSafetyBackup` | Skips the confirmation or the `pre-restore` backup. Not recommended. `-Force` without `-Parts` restores everything |

### 5.1 Restore parts

The question shows how many files of each part the chosen backup holds (counts differ per PC):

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
| Desktop app | Everything else in `Claude-Data\claude_<id>`, plus `%APPDATA%\Claude*` and the other Claude folders in section 3 |
| Other | Everything else in `%USERPROFILE%\.claude` |

Every file belongs to exactly one part, so choosing all seven parts equals everything.

## 6. Soft Reset and Hard Reset

Workflow:

1. Questions: Soft Reset only, "Also delete app downloads?" (`-PurgeRuntime`, about 10 GB, default No; Hard Reset always deletes them). Both: "Keep Claude Code sessions and Cowork tasks?" (`-KeepSessions`, default Yes, section 6.1). Both: "Show the preview first?" (default Yes).
2. Claude must be closed. The preview only reads files and runs either way.
3. Preview: every item marked KEEP, TRIM (keeps only account keys) or DELETE, plus DENY-locked folders marked `[deleted]` or `[kept: inside a kept item]`. Nothing changes yet.
4. You confirm, then type `RESET` (Soft) or `HARD RESET` (Hard).
5. Remove DENY permissions from locked folders in the Claude data folders and scan again until none is left. You own these folders, so no administrator rights are needed. The original permissions (SDDL) are recorded in `backups\history.jsonl`.
6. Make and check a `pre-soft-reset` or `pre-hard-reset` backup, which now includes the unlocked folders. If any file could not be read, the reset stops and deletes nothing.
7. Delete the DELETE items, trim the TRIM items, check that every KEEP item is still there, record a history line.

| Item | Soft Reset | Hard Reset |
|---|---|---|
| `CLAUDE.md`, settings, hooks, skills, plugins, agents, project memory, transcripts | Deleted | Deleted |
| Desktop MCP config, extensions, Cowork and Code sessions, caches, logs | Deleted | Deleted |
| Sessions and Cowork tasks with Keep sessions (section 6.1) | Kept | Kept |
| `%USERPROFILE%\.claude\.credentials.json` (Claude Code sign-in) | Kept | Deleted |
| `%USERPROFILE%\.claude.json`, `%USERPROFILE%\.claude\.claude.json` | Trimmed to account, onboarding and migration keys | Deleted |
| `Claude-Data\claude_<id>\config.json`, `Local State`, `Network\` (Desktop sign-in) | Kept | Deleted |
| Folders with DENY permissions (for example in `.claude\projects`) | Unlocked, backed up, deleted | Unlocked, backed up, deleted |
| `Claude-Data\claude_<id>\vm_bundles`, `claude-code`, `claude-code-vm` (app downloads) | Kept unless you chose to delete them | Deleted |
| `%LOCALAPPDATA%\Packages\Claude_<id>\LocalCache` (tool caches: trivy, Prisma, Playwright, node-gyp) | Kept | Deleted, not backed up (downloaded again) |
| `%LOCALAPPDATA%\Packages\Claude_<id>` Windows folders (`Settings`, `SystemAppData`, `AC`) | Kept | Kept |
| `%APPDATA%\Claude\.user-data-left.claude_<id>` (0-byte data-location marker) | Kept | Kept |

Notes:

- Soft Reset keeps `config.json` whole, so the Desktop window size, theme and language stay as they are.
- Hard Reset removes the sign-in from this PC only. Ending the session on Anthropic's servers is up to you.
- The data-location marker is not your data: it tells the app where its data folder is, and the effect of deleting it is not documented.
- Undo: Restore the `pre-soft-reset` or `pre-hard-reset` backup. After a Hard Reset, log in again.

### 6.1 Keep sessions

Claude Code sessions and Cowork tasks are stored only on this PC. Cloud sessions and claude.ai chats are stored on Anthropic's servers; no reset changes them.

| Kept with Keep sessions | Content |
|---|---|
| `%USERPROFILE%\.claude\projects\` | Session transcripts (`<id>.jsonl`) and per-project memory. A DENY-locked folder inside it is unlocked and kept |
| `%USERPROFILE%\.claude\file-history\` | File checkpoints used to rewind a session |
| `Claude-Data\claude_<id>\claude-code-sessions\` | Code tab sidebar entries (title, folder, model), stored per account |
| `Claude-Data\claude_<id>\local-agent-mode-sessions\` | Cowork tasks |
| `Claude-Data\claude_<id>\git-worktrees.json` | Which session uses which git worktree |
| `Claude-Data\claude_<id>\side-session-notes\` | Notes passed between linked sessions |

After a Hard Reset with Keep sessions, the sessions appear again once you sign in to the same account. Per-project Claude Code settings in `.claude.json` (trust, allowed tools, project MCP servers) are still reset, so Claude Code may ask you to trust a folder again.

## 7. Online backups (GitHub)

### 7.1 How it works

| Item | Detail |
|---|---|
| Storage | Private repository, by default `<your GitHub login>/claude-desktop-backup-files`. Each backup is one GitHub Release with the zip attached |
| Sign-in | The GitHub CLI (`gh`) and its own sign-in. The script never reads, stores or asks for a GitHub password or token |
| Private only | Checked before every online action. A public repository is refused |
| Large backups | A zip of 1900 MB or more is split into `.001`, `.002`, ... parts and joined again on download |
| Integrity | The release notes record the zip's `sha256`, `size` and `parts`. The download checks the fingerprint; restore then checks every file in the zip |
| Other repository | `cloud.json` next to `Claude-Backup-Manager.cmd`: `{ "repo": "owner/name" }` |
| History | `Upload`, `Download` and `Online setup` results appear in the status line |

GitHub limits (docs.github.com, "About releases", verified 2026-12): each file in a release must be under 2 GiB, a release can hold up to 1000 files, and there is no limit on total release size or bandwidth.

### 7.2 Readiness check

Runs before every online action; the status line shows the result or the reason:

1. `gh` installed? If not: "GitHub CLI (gh) is not installed".
2. `gh` signed in? If not: "not signed in to GitHub CLI (run: gh auth login)".
3. Repository: `cloud.json` if it exists, otherwise `<your GitHub login>/claude-desktop-backup-files`.
4. Repository exists? If not: "not found (menu option 6 creates it)".
5. Repository private? If not, every online action is refused.

### 7.3 Setup (menu 6)

1. `gh` missing: shows `winget install --id GitHub.cli --exact`.
2. Not signed in: tells you to run `gh auth login` in a terminal; you type your GitHub details there yourself.
3. Repository missing: asks "Create the PRIVATE GitHub repository ...? [Y/n]", creates it as private with a README (GitHub needs one commit before it can hold releases), checks again, records `Online setup OK`.

### 7.4 Upload (menu 1 with Y, or menu 5)

1. Readiness check.
2. Accept only zips made by this tool (`claude-backup_<date-time>_<label>.zip`).
3. Skip a backup that is already online.
4. Compute the SHA-256 fingerprint and size.
5. Split a zip of 1900 MB or more into parts in a temporary folder.
6. Create the release: tag and title = zip name, files attached, fingerprint, size and parts in the notes.
7. Read the release back and confirm total size and number of parts; a mismatch is reported as an incomplete online copy.
8. Delete the temporary parts, record `Upload OK`. If the upload fails after a backup, the backup stays on this PC and the status shows `Upload FAILED`.

### 7.5 Restore from online (menu 2)

The backup list combines this PC and the repository (releases whose name starts with `claude-backup_`, newest first):

```text
  [ 1] claude-backup_20261210-091500_manual.zip  (893.1 MB)  [this PC + online]
  [ 2] claude-backup_20261209-180200_manual.zip  (891.7 MB)  [online]
  [ 3] claude-backup_20261208-115529_test.zip    (890.4 MB)  [this PC]
```

A `[this PC]` or `[this PC + online]` choice uses the local zip. An `[online]` choice: check free space, download all parts to a temporary folder, check the number of parts, join them, compare the SHA-256 with the one recorded at upload (on a mismatch: "Nothing was restored."), move the zip into `backups\`, record `Download OK`. The normal restore (section 5) then continues.

### 7.6 Daily use and privacy

| Task | How |
|---|---|
| Back up and upload | Menu `1`, answer Y to the upload question |
| Upload older backups | Menu `5`, pick numbers or `A` for all that are not online yet |
| Restore from online | Menu `2`, pick a backup marked `[online]` |
| Delete an online backup | On GitHub: `https://github.com/<your-login>/claude-desktop-backup-files`, Releases, delete the release and its tag |

Backups never contain your login (section 3.1). They do contain your instructions, settings, project memory and Claude Code conversations, which can include file contents or keys you pasted in a session. A private repository is visible only to you and the people you invite, but it is stored on GitHub's servers. Upload only what you are comfortable storing there.

## 8. Safety nets

| Risk | Protection |
|---|---|
| Copying or deleting files Claude is using | Claude must be closed |
| Accidental clicks | Typed confirmation: `RESTORE`, `RESET`, `HARD RESET` |
| Losing anything | Automatic backup before every restore and reset |
| Damaged or incomplete zip | SHA-256 check of every file after backup and before restore |
| Stolen backup used to get into your account | No login data in any backup |
| Logged out by a restore | Restore never touches the current login |
| Not knowing what ran last | History log and status line |
| Backup ends up in a public place | Online: private repository only, checked before every action |
| GitHub sign-in exposed | `gh` handles it; the script never reads a token |
| Broken upload or corrupted download | Size and part check after upload; SHA-256 check on download |
| Files above GitHub's 2 GiB limit | Split into 1900 MB parts, joined on download |
| Uploading the same backup twice | A backup already online is skipped |

## 9. Known limits

| Limit | Detail |
|---|---|
| Storage layout | Verified 2026-12 with Claude Desktop 18.35363.2.0 (MSIX). Anthropic does not document it, and a later version can move files. After each Claude update, check the reset preview before you confirm |
| Login | Backups never contain login data. After a Hard Reset, or a restore on a new PC, you log in again |
| Access-denied folders | Backup and restore skip a folder whose permissions deny your account and list it as a warning. Both resets remove its DENY permissions first. A folder you do not own cannot be unlocked without administrator rights; the reset reports it and leaves it |
| Server-side data | Chats, Projects and account settings on claude.ai are stored on the server. A local reset does not change them |

## 10. License requirements

Created by Mark Jommer, licensed under the [Apache License 2.0](../LICENSE). Use, change and share it, including commercially, if you keep the credit:

| Requirement | Source |
|---|---|
| Ship a copy of `LICENSE` with your copy or fork | Apache-2.0 Section 4(a) |
| Mark the files you changed | Apache-2.0 Section 4(b) |
| Keep the copyright and license header in every source file | Apache-2.0 Section 4(c) |
| Ship a readable copy of [NOTICE](../NOTICE), which credits Mark Jommer as the creator | Apache-2.0 Section 4(d) |

These apply however a copy is made: forked, copied, rewritten, translated to another language, or produced by an AI coding agent or assistant.
