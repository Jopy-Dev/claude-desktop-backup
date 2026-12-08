# Claude Desktop Backup Manager
# Copyright 2026 Mark Jommer (https://github.com/Jopy-Dev/claude-desktop-backup)
# Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE.
# Derivative works must keep this notice and the NOTICE file (Apache-2.0 Section 4).
# SPDX-License-Identifier: Apache-2.0

<#
.SYNOPSIS
    Back up Claude Desktop + Claude Code user data into a verified, timestamped zip.
.DESCRIPTION
    Writes backups\claude-backup_<yyyyMMdd-HHmmss>_<label>.zip with a _manifest.json
    (every file's size + SHA-256) and appends one line to backups\history.jsonl.
    Close Claude first. Caches, logs and app-managed runtime downloads are skipped unless -Full
    (runtime downloads such as the Cowork VM image are never backed up; the app downloads them again).
    Sign-in data is never backed up: .credentials.json, Local State, cookie stores and device
    registrations are left out, and login keys are removed from config.json and .claude.json.
.PARAMETER Label
    Short name added to the file name (letters, digits, . _ -).
.PARAMETER Full
    Also include Chromium caches and log folders.
.PARAMETER AllowRunning
    Back up while Claude runs; locked files are skipped and listed.
.PARAMETER Keep
    Keep only the newest N backups (0 = keep all, the default).
.PARAMETER List
    Show existing backups and exit.
.PARAMETER Upload
    After the backup, upload it to your private GitHub repository (online backups).
.EXAMPLE
    .\Backup-Claude.ps1 -Label before-update
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [string]$Label = 'manual',
    [switch]$Full,
    [switch]$AllowRunning,
    [ValidateRange(0, 10000)][int]$Keep = 0,
    [switch]$List,
    [switch]$Upload
)
. (Join-Path $PSScriptRoot 'ClaudeBackup.Common.ps1')

try {
    if ($List) {
        $b = @(Get-BackupFiles)
        if ($b.Count -eq 0) { Write-Host 'No backups yet.'; exit 0 }
        $b | Format-Table @{ n = '#'; e = { [array]::IndexOf($b, $_) + 1 } }, Name, @{ n = 'Size'; e = { Format-Size $_.Length } }, LastWriteTime -AutoSize | Out-String | Write-Host
        exit 0
    }
    $r = New-ClaudeBackup -Label $Label -Full:$Full -AllowRunning:$AllowRunning -Keep $Keep
    Write-Host ''
    Write-Host "Backup complete: $($r.Path)" -ForegroundColor Green
    Write-Host 'It has no login data. It still holds your settings, instructions and Claude Code chat history: keep it private.' -ForegroundColor Yellow
    if ($Upload) {
        try { Publish-CloudBackup $r.Path }
        catch {
            Write-Host "UPLOAD FAILED: $($_.Exception.Message) The backup is safe on this PC." -ForegroundColor Red
            try { Add-History @{ action = 'Upload'; file = (Split-Path -Leaf $r.Path); result = 'failed'; error = $_.Exception.Message } } catch { }
            exit 1
        }
    }
    exit 0
} catch {
    Write-Host ''
    Write-Host "BACKUP FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
    try { Add-History @{ action = 'backup'; label = $Label; result = 'failed'; error = $_.Exception.Message } } catch { }
    exit 1
}
