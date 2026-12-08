# Claude Desktop Backup Manager
# Copyright 2026 Mark Jommer (https://github.com/Jopy-Dev/claude-desktop-backup)
# Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE.
# Derivative works must keep this notice and the NOTICE file (Apache-2.0 Section 4).
# SPDX-License-Identifier: Apache-2.0

<#
.SYNOPSIS
    Reset Claude Desktop + Claude Code to a freshly installed state (Soft keeps the sign-in, Hard removes it).
.DESCRIPTION
    Both types first remove DENY permissions from locked folders in the Claude data folders (you own
    them, so no admin rights are needed), then make and verify a "pre-reset" backup, then delete.
    Soft reset - deletes all user data except the sign-in material:
      %USERPROFILE%\.claude\.credentials.json                        kept (Claude Code CLI sign-in)
      %USERPROFILE%\.claude.json, %USERPROFILE%\.claude\.claude.json trimmed to account + onboarding keys
      Claude-Data\claude_*\config.json, Local State, Network\       kept (Claude Desktop sign-in)
      Claude-Data\claude_*\vm_bundles, claude-code*                 kept unless -PurgeRuntime (app downloads)
    Hard reset - deletes everything, including the sign-in, the app downloads and the tool caches in
      %LOCALAPPDATA%\Packages\Claude_*\LocalCache. You sign in again afterwards.
    Both types keep %APPDATA%\Claude (the app's 0-byte data-location marker).
    Deleted: CLAUDE.md, settings.json, hooks, skills, plugins, agents, project memory and transcripts,
    MCP servers, extensions, Cowork and Code sessions, caches, logs.
    Roll back with Restore-Claude.ps1: pick the pre-reset backup. Backups hold no login, so after
    undoing a hard reset you sign in again.
.PARAMETER Type
    Soft (default) keeps the sign-in. Hard removes it.
.PARAMETER DryRun
    Show what would be deleted and kept; change nothing.
.PARAMETER Force
    Do not ask for confirmation.
.PARAMETER PurgeRuntime
    Soft reset: also delete the Cowork VM image and bundled Claude Code binaries (about 10 GB;
    downloaded again). A hard reset always deletes them.
.PARAMETER KeepSessions
    Keep Claude Code sessions (sidebar list, transcripts, project memory, rewind checkpoints,
    worktree links) and Cowork tasks. After a hard reset they show again once you sign in to the
    same account.
.EXAMPLE
    .\Reset-Claude.ps1 -Type Hard -DryRun
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('Soft', 'Hard')][string]$Type = 'Soft',
    [switch]$DryRun,
    [switch]$Force,
    [switch]$PurgeRuntime,
    [switch]$KeepSessions
)
. (Join-Path $PSScriptRoot 'ClaudeBackup.Common.ps1')

$Hard = $Type -eq 'Hard'
# Soft reset: top-level keys kept when .claude.json is trimmed (account identity, onboarding, migrations).
$ClaudeJsonKeep = @('oauthAccount', 'userID', 'hasCompletedOnboarding', 'lastOnboardingVersion', 'firstStartTime',
    'installMethod', 'autoUpdates', 'autoUpdatesProtectedForNative', 'migrationVersion',
    'opusProMigrationComplete', 'sonnet1m45MigrationComplete')

# -KeepSessions: top-level items that hold Claude Code sessions and Cowork tasks (verified 2026-12).
#   projects\                   session transcripts (<id>.jsonl) and per-project memory
#   file-history\               file checkpoints used to rewind a session
#   claude-code-sessions\       Code tab sidebar entries (title, folder, model) per account
#   local-agent-mode-sessions\  Cowork tasks
#   git-worktrees.json          which session uses which git worktree
#   side-session-notes\         notes passed between linked sessions
$script:SessionItems = @{
    'home-claude'  = @('projects', 'file-history')
    'desktop-data' = @('claude-code-sessions', 'local-agent-mode-sessions', 'git-worktrees.json', 'side-session-notes')
}

function Get-ItemSize($Item) {
    if (-not $Item.PSIsContainer) { return $Item.Length }
    $o = [System.IO.EnumerationOptions]::new()
    $o.RecurseSubdirectories = $true; $o.IgnoreInaccessible = $true; $o.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
    return Get-Total $Item.EnumerateFiles('*', $o) 'Length'
}

# Decide, per top-level item of each root, whether to keep, trim or delete it.
function Get-ResetPlan {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($r in Get-BackupRoots) {
        if (-not (Test-Path -LiteralPath $r.Path)) { continue }
        $kind = Get-RootKind $r.Id
        $children = if ($r.Type -eq 'Files') {
            @(Get-ChildItem -LiteralPath $r.Path -Force -File -Filter $r.Pattern)
        } else {
            @(Get-ChildItem -LiteralPath $r.Path -Force)
        }
        foreach ($c in $children) {
            $action = 'delete'
            if ($KeepSessions -and $script:SessionItems.ContainsKey($kind) -and $script:SessionItems[$kind] -contains $c.Name) {
                $items.Add([pscustomobject]@{ Root = $r.Id; Name = $c.Name; Path = $c.FullName; IsDir = $c.PSIsContainer; Size = (Get-ItemSize $c); Action = 'keep' })
                continue
            }
            switch ($kind) {
                'home-claude' {
                    if (-not $Hard -and $c.Name -ieq '.credentials.json') { $action = 'keep' }
                    elseif (-not $Hard -and $c.Name -ieq '.claude.json' -and -not $c.PSIsContainer) { $action = 'trim' }
                }
                'home-claude-json' {
                    if (-not $Hard -and $c.Name -ieq '.claude.json') { $action = 'trim' }
                }
                'desktop-data' {
                    if (-not $Hard -and @('config.json', 'Local State', 'Network') -contains $c.Name) { $action = 'keep' }
                    elseif (-not $Hard -and -not $PurgeRuntime -and $script:RuntimeDirNames -contains $c.Name -and $c.Name -ne 'downloads-under-way') { $action = 'keep' }
                }
                'roaming-claude' { $action = 'keep' }
            }
            $size = if ($c.PSIsContainer) {
                $o = [System.IO.EnumerationOptions]::new()
                $o.RecurseSubdirectories = $true; $o.IgnoreInaccessible = $true; $o.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
                Get-Total $c.EnumerateFiles('*', $o) 'Length'
            } else { $c.Length }
            $items.Add([pscustomobject]@{ Root = $r.Id; Name = $c.Name; Path = $c.FullName; IsDir = $c.PSIsContainer; Size = $size; Action = $action })
        }
    }
    # Hard reset only: caches of tools that ran inside the Claude MSIX package (trivy, Prisma, Playwright,
    # node-gyp). Uninstalling the app removes them too; they are downloaded again and are not backed up.
    # The package's own Windows folders (Settings, SystemAppData, AC, ...) are never touched.
    if ($Hard) {
        $pkgBase = Join-Path $env:LOCALAPPDATA 'Packages'
        if (Test-Path -LiteralPath $pkgBase) {
            foreach ($pkg in Get-ChildItem -LiteralPath $pkgBase -Directory -Force -Filter 'Claude_*') {
                $lc = Join-Path $pkg.FullName 'LocalCache'
                if (-not (Test-Path -LiteralPath $lc)) { continue }
                foreach ($c in Get-ChildItem -LiteralPath $lc -Force) {
                    $size = if ($c.PSIsContainer) {
                        $o = [System.IO.EnumerationOptions]::new()
                        $o.RecurseSubdirectories = $true; $o.IgnoreInaccessible = $true; $o.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
                        Get-Total $c.EnumerateFiles('*', $o) 'Length'
                    } else { $c.Length }
                    $items.Add([pscustomobject]@{ Root = "package-cache@$($pkg.Name)"; Name = $c.Name; Path = $c.FullName; IsDir = $c.PSIsContainer; Size = $size; Action = 'delete' })
                }
            }
        }
    }
    return $items
}

$actionName = "$Type Reset"
try {
    if (-not $DryRun) { [void](Assert-ClaudeClosed) }
    Write-Step "Scanning ($actionName$(if ($Hard) { ': sign-in is removed too' } else { ': sign-in is kept' })$(if ($KeepSessions) { ', sessions are kept' }))"
    $script:DeniedPaths.Clear()
    foreach ($r in Get-BackupRoots) { [void](Get-RootFiles $r $true) }
    $plan = Get-ResetPlan
    foreach ($g in ($plan | Group-Object Root)) {
        Write-Host ''
        Write-Host "  $($g.Name)" -ForegroundColor White
        foreach ($i in ($g.Group | Sort-Object Action, Name)) {
            $color = switch ($i.Action) { 'keep' { 'Green' } 'trim' { 'Yellow' } default { 'Gray' } }
            Write-Host ('    {0,-7} {1,-45} {2,10}' -f $i.Action.ToUpper(), ($i.Name + $(if ($i.IsDir) { '\' } else { '' })), (Format-Size $i.Size)) -ForegroundColor $color
        }
    }
    $del = @($plan | Where-Object Action -eq 'delete')
    Write-Host ''
    Write-Host "$actionName will delete $($del.Count) items ($(Format-Size (Get-Total $del 'Size'))). $(if ($Hard) { 'KEEP = data-location marker' } else { 'KEEP = sign-in / app downloads' })$(if ($KeepSessions) { ' / sessions' })$(if (-not $Hard) { ', TRIM = .claude.json reduced to account keys' })."
    if ($Hard) { Write-Warn2 'Hard reset signs you out on this PC. You will sign in again in Claude Desktop and Claude Code.' }
    $lockedBefore = @($script:DeniedPaths)
    if ($lockedBefore.Count -gt 0) {
        Write-Warn2 'These folders have DENY permissions. Their DENY entries are removed and they are backed up, then:'
        $keptRoots = @($plan | Where-Object Action -eq 'keep' | ForEach-Object { $_.Path.TrimEnd('\') + '\' })
        foreach ($p in $lockedBefore) {
            $kept = @($keptRoots | Where-Object { ($p + '\').StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
            Write-Info ("  {0}  {1}" -f $(if ($kept) { '[kept: inside a kept item]' } else { '[deleted]' }), $p)
        }
    }
    if ($DryRun) { Write-Host 'Dry run: nothing was changed.' -ForegroundColor Green; exit 0 }

    if (-not $Force) {
        $word = if ($Hard) { 'HARD RESET' } else { 'RESET' }
        Write-Host ''
        Write-Host 'A verified backup is made first. Then the items marked DELETE are removed.' -ForegroundColor Yellow
        $ans = Read-Host "Type $word to continue"
        if ($ans -cne $word) { Stop-Cancelled }
    }

    $unlocked = @()
    if ($lockedBefore.Count -gt 0) {
        Write-Step 'Removing DENY permissions'
        $unlocked = @(Unlock-AllDeniedPaths)
        # Folders that look different now (more files after unlocking) are planned again.
        $plan = Get-ResetPlan
        $del = @($plan | Where-Object Action -eq 'delete')
    }

    Write-Step 'Pre-reset backup (required)'
    $b = New-ClaudeBackup -Label "pre-$($Type.ToLower())-reset"
    if ($b.Skipped -gt 0 -or -not $b.ClaudeClosed) { throw "The pre-reset backup is incomplete ($($b.Skipped) files skipped). Reset stopped; nothing was deleted." }
    Write-Ok "Saved $($b.Path)"

    Write-Step 'Resetting'
    $errors = [System.Collections.Generic.List[string]]::new()
    foreach ($i in $plan) {
        try {
            switch ($i.Action) {
                'delete' {
                    if (-not $i.IsDir) { Remove-FileForce $i.Path; Write-Info "deleted $($i.Path)"; break }
                    Remove-Item -LiteralPath $i.Path -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable rmErr
                    if (-not (Test-Path -LiteralPath $i.Path)) { Write-Info "deleted $($i.Path)"; break }
                    # Only access-denied folders (and the parents that hold them) may remain.
                    $left = @(Get-ChildItem -LiteralPath $i.Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not (Test-OnDeniedPath $_.FullName) })
                    if ($left.Count -eq 0 -and (Test-OnDeniedPath $i.Path)) { Write-Info "deleted $($i.Path) (access-denied folder left in place)" }
                    else { $errors.Add("$($i.Path): $($left.Count) items not deleted. $(@($rmErr | Select-Object -First 1 | ForEach-Object { $_.Exception.Message }))") }
                }
                'trim' {
                    Limit-JsonKeys $i.Path $ClaudeJsonKeep
                    Write-Info "trimmed $($i.Path)"
                }
            }
        } catch { $errors.Add("$($i.Path): $($_.Exception.Message)") }
    }

    # Kept items (sign-in for a soft reset) must still be there.
    $missing = @($plan | Where-Object { $_.Action -eq 'keep' -and -not (Test-Path -LiteralPath $_.Path) })
    foreach ($x in $missing) { $errors.Add("kept item is missing: $($x.Path)") }

    foreach ($x in $script:DeniedPaths) { $errors.Add("still locked (DENY could not be removed): $x") }

    Add-History @{ action = $actionName; backup = (Split-Path -Leaf $b.Path); deleted = $del.Count; purgeRuntime = ($Hard -or [bool]$PurgeRuntime); keepSessions = [bool]$KeepSessions; unlocked = $unlocked; errors = $errors.Count; result = $(if ($errors.Count) { 'partial' } else { 'ok' }) }
    Write-Host ''
    if ($errors.Count -gt 0) {
        $errors | Select-Object -First 20 | ForEach-Object { Write-Warn2 $_ }
        Write-Host "$actionName finished with $($errors.Count) errors. Backup: $($b.Path)" -ForegroundColor Red
        exit 1
    }
    if ($Hard) {
        Write-Host 'Hard reset complete. Start Claude and sign in again.' -ForegroundColor Green
    } else {
        Write-Host 'Soft reset complete. Start Claude: it should open signed in, with default settings.' -ForegroundColor Green
    }
    Write-Host "To undo: Restore, pick $(Split-Path -Leaf $b.Path)$(if ($Hard) { ', then sign in again' })."
    exit 0
} catch [System.OperationCanceledException] {
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    exit 2
} catch {
    Write-Host ''
    Write-Host "$($actionName.ToUpper()) FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
    try { Add-History @{ action = $actionName; result = 'failed'; error = $_.Exception.Message } } catch { }
    exit 1
}
