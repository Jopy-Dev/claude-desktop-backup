# Claude Desktop Backup Manager
# Copyright 2026 Mark Jommer (https://github.com/Jopy-Dev/claude-desktop-backup)
# Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE.
# Derivative works must keep this notice and the NOTICE file (Apache-2.0 Section 4).
# SPDX-License-Identifier: Apache-2.0

<#
.SYNOPSIS
    Menu for Claude Desktop backup, restore, soft reset, hard reset and online backups. Started by Claude-Backup-Manager.cmd.
.DESCRIPTION
    Shows the last action with its result and time, the backup count and the sign-in state, then
    runs the chosen action: Backup-Claude.ps1, Restore-Claude.ps1 or Reset-Claude.ps1 (-Type Soft|Hard).
    Every action that changes data asks for a typed confirmation and makes a backup first.
.PARAMETER Action
    Run one action without the menu: Backup, Restore, SoftReset, HardReset, Upload, OnlineSetup or Status.
.EXAMPLE
    .\ClaudeManager.ps1 -Action Status
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('Menu', 'Backup', 'Restore', 'SoftReset', 'HardReset', 'Upload', 'OnlineSetup', 'Status')][string]$Action = 'Menu'
)
. (Join-Path $PSScriptRoot 'ClaudeBackup.Common.ps1')

function Read-YesNo([string]$Question, [bool]$Default = $false) {
    $hint = if ($Default) { '[Y/n]' } else { '[y/N]' }
    $a = "$(Read-Host "$Question $hint")".Trim()
    if (-not $a) { return $Default }
    return $a -match '^[yY]'
}

function Show-Status {
    $backups = @(Get-BackupFiles)
    $sign = Get-SignInState
    $running = @(Get-ClaudeProcesses).Count -gt 0
    Write-Host ''
    Write-Host "  Claude Desktop Backup Manager $script:ToolVersion" -ForegroundColor White
    Write-Host '  ------------------------------------------------------------'
    $last = Get-LastActionText
    $color = if ($last -match ' (FAILED|PARTIAL)') { 'Red' } elseif ($last -match ' OK:') { 'Green' } else { 'Gray' }
    Write-Host "  $last" -ForegroundColor $color
    $latest = if ($backups.Count) { "$($backups[0].Name) ($(Format-Size $backups[0].Length))" } else { 'none' }
    Write-Host "  Backups: $($backups.Count)   Latest: $latest"
    Write-Host ("  Signed in on this PC: Claude Desktop {0}, Claude Code CLI {1}" -f $(if ($sign.Desktop) { 'yes' } else { 'no' }), $(if ($sign.Cli) { 'yes' } else { 'no' }))
    $cs = $null
    try { $cs = Get-CloudStatus -Refresh } catch { }
    if ($cs -and $cs.Ready) {
        $n = '?'
        try { $n = @(Get-CloudBackups).Count } catch { }
        Write-Host "  Online backups: $n in $($cs.Repo) (private)"
    } else {
        Write-Host "  Online backups: not set up$(if ($cs -and $cs.Reason) { " ($($cs.Reason))" })" -ForegroundColor DarkGray
    }
    if ($running) { Write-Host '  Claude is running: quit it (tray icon > Quit) before Backup, Restore or Reset.' -ForegroundColor Yellow }
    Write-Host '  ------------------------------------------------------------'
}

function Invoke-Backup {
    $label = "$(Read-Host 'Backup label (Enter = manual)')".Trim()
    if (-not $label) { $label = 'manual' }
    $up = $false
    $cs = Get-CloudStatus
    if ($cs.Ready) { $up = Read-YesNo "Also upload it to your private GitHub repository $($cs.Repo)?" $true }
    & (Join-Path $PSScriptRoot 'Backup-Claude.ps1') -Label $label -Upload:$up
}

# Upload backups from this PC that are not online yet.
function Invoke-Upload {
    $cs = Get-CloudStatus -Refresh
    if (-not $cs.Ready) { throw "Online backups are not set up: $($cs.Reason). Choose option 6 first." }
    $onlineTags = @(Get-CloudBackups | ForEach-Object Tag)
    $todo = @(Get-BackupFiles | Where-Object { $onlineTags -notcontains [System.IO.Path]::GetFileNameWithoutExtension($_.Name) })
    if ($todo.Count -eq 0) { Write-Host 'Every backup on this PC is already online.' -ForegroundColor Green; return }
    for ($i = 0; $i -lt $todo.Count; $i++) { Write-Host ('  [{0,2}] {1}  ({2})' -f ($i + 1), $todo[$i].Name, (Format-Size $todo[$i].Length)) }
    $ans = "$(Read-Host 'Backups to upload: A = all, or numbers separated by commas (Q = quit)')".Trim()
    if (-not $ans -or $ans -match '^[qQ]') { Write-Host 'Cancelled. Nothing was uploaded.' -ForegroundColor Yellow; return }
    $pick = if ($ans -match '^[aA]') { $todo } else {
        foreach ($tok in ($ans -split '[,\s]+' | Where-Object { $_ })) {
            $k = 0
            if (-not [int]::TryParse($tok, [ref]$k) -or $k -lt 1 -or $k -gt $todo.Count) { throw "Invalid number: $tok" }
            $todo[$k - 1]
        }
    }
    foreach ($b in @($pick | Select-Object -Unique)) {
        try { Publish-CloudBackup $b.FullName }
        catch {
            Write-Host "UPLOAD FAILED for $($b.Name): $($_.Exception.Message)" -ForegroundColor Red
            Add-History @{ action = 'Upload'; file = $b.Name; result = 'failed'; error = $_.Exception.Message }
            $global:LASTEXITCODE = 1
            return
        }
    }
    $global:LASTEXITCODE = 0
}

# Check the GitHub CLI sign-in and create the private repository if needed.
function Invoke-OnlineSetup {
    $cs = Get-CloudStatus -Refresh
    if (-not (Get-GhPath)) {
        Write-Host 'Install the GitHub CLI first, then run this option again:' -ForegroundColor Yellow
        Write-Host '  winget install --id GitHub.cli --exact'
        return
    }
    if (-not $cs.Repo) {
        Write-Host "Sign in to GitHub first ($($cs.Reason)). In a terminal run:" -ForegroundColor Yellow
        Write-Host '  gh auth login'
        Write-Host 'You type your GitHub details there yourself; this tool never sees them.'
        return
    }
    if ($cs.Ready) { Write-Host "Online backups are ready: $($cs.Repo) (private)." -ForegroundColor Green; return }
    if ($cs.Exists) { throw $cs.Reason }
    if (-not (Read-YesNo "Create the PRIVATE GitHub repository $($cs.Repo) for your backups?" $true)) { Write-Host 'Cancelled.' -ForegroundColor Yellow; return }
    [void](New-CloudRepo)
}

function Invoke-Restore {
    Write-Host 'Backups contain no login. Restore keeps your current login as it is.'
    $sign = Get-SignInState
    if (-not ($sign.Desktop -or $sign.Cli)) {
        Write-Host 'You are signed out on this PC: after the restore, open Claude and sign in.' -ForegroundColor Yellow
    }
    & (Join-Path $PSScriptRoot 'Restore-Claude.ps1')
}

function Invoke-Reset([string]$Type) {
    $purge = $false
    if ($Type -eq 'Hard') {
        Write-Host 'HARD RESET deletes everything: settings, locked (DENY) folders, app downloads, tool caches AND your sign-in on this PC.' -ForegroundColor Yellow
        Write-Host 'You sign in again afterwards.' -ForegroundColor Yellow
    } else {
        Write-Host 'SOFT RESET deletes everything, including locked (DENY) folders, and keeps your sign-in.' -ForegroundColor Cyan
        $purge = Read-YesNo 'Also delete app downloads (Cowork VM image + Claude Code binaries, about 10 GB, downloaded again later)?' $false
    }
    $keep = Read-YesNo 'Keep your Claude Code sessions and Cowork tasks (sidebar list, chat history, project memory)?' $true
    $preview = Read-YesNo 'Show the list of what is deleted and kept first, without changing anything?' $true
    $resetScript = Join-Path $PSScriptRoot 'Reset-Claude.ps1'
    if ($preview) {
        & $resetScript -Type $Type -PurgeRuntime:$purge -KeepSessions:$keep -DryRun
        if (-not (Read-YesNo "Continue with the $Type Reset?" $false)) { Write-Host 'Cancelled. Nothing was changed.' -ForegroundColor Yellow; return }
    }
    & $resetScript -Type $Type -PurgeRuntime:$purge -KeepSessions:$keep
}

function Invoke-Choice([string]$Choice) {
    switch ($Choice) {
        'Backup'    { Invoke-Backup }
        'Restore'   { Invoke-Restore }
        'SoftReset' { Invoke-Reset 'Soft' }
        'HardReset' { Invoke-Reset 'Hard' }
        'Upload'    { Invoke-Upload }
        'OnlineSetup' { Invoke-OnlineSetup; $global:LASTEXITCODE = 0 }
        'Status'    { Show-Status; $global:LASTEXITCODE = 0 }
    }
}

if ($Action -ne 'Menu') {
    $global:LASTEXITCODE = 0
    Invoke-Choice $Action
    exit $global:LASTEXITCODE
}

while ($true) {
    try { Clear-Host } catch { }  # no console when input is piped
    Show-Status
    Write-Host ''
    Write-Host '  [1] Backup       Save everything to a verified zip'
    Write-Host '  [2] Restore      Bring back a backup (makes a safety backup first)'
    Write-Host '  [3] Soft Reset   Everything except sign-in (you stay signed in)'
    Write-Host '  [4] Hard Reset   Everything, including sign-in (you sign in again)'
    Write-Host '  [5] Upload       Copy backups from this PC to your private GitHub repository'
    Write-Host '  [6] Online setup Check GitHub sign-in and create the private backup repository'
    Write-Host '  [Q] Quit'
    Write-Host ''
    $c = "$(Read-Host '  Choose')".Trim().ToUpperInvariant()
    $choice = switch ($c) { '1' { 'Backup' } '2' { 'Restore' } '3' { 'SoftReset' } '4' { 'HardReset' } '5' { 'Upload' } '6' { 'OnlineSetup' } 'Q' { 'Quit' } default { '' } }
    if ($choice -eq 'Quit') { break }
    if (-not $choice) { continue }
    Write-Host ''
    try { Invoke-Choice $choice } catch { Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red }
    Write-Host ''
    [void](Read-Host 'Press Enter to return to the menu')
}
exit 0
