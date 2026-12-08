# Claude Desktop Backup Manager
# Copyright 2026 Mark Jommer (https://github.com/Jopy-Dev/claude-desktop-backup)
# Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE.
# Derivative works must keep this notice and the NOTICE file (Apache-2.0 Section 4).
# SPDX-License-Identifier: Apache-2.0

<#
.SYNOPSIS
    Restore Claude Desktop + Claude Code user data from a backup made by Backup-Claude.ps1.
.DESCRIPTION
    1. Verifies every file in the zip (size + SHA-256) before anything is changed.
    2. Makes a "pre-restore" safety backup of the current state (skip with -NoSafetyBackup).
    3. Replace mode (default): files inside the backup's scope that are not in the backup are
       deleted, so the result matches the backup. Merge mode: only overwrites / adds files.
    Your CURRENT sign-in is always kept: backups contain no login data, the sign-in files on this PC
    are never touched, and the login keys inside config.json / .claude.json keep their current values
    (or stay absent when you are signed out). After a Hard Reset, sign in again.
    Backups made by version 1.0 / 1.1 contained login files: restore ignores them.
    You choose the backup (numbered list) and then what to restore from it: everything, or only
    some parts (Instructions, Settings, Skills, Plugins, Sessions, Desktop, Other). Parts you do not
    choose are left exactly as they are now.
.PARAMETER BackupFile
    Zip path or file name inside backups\. Omit to pick from a list.
.PARAMETER Parts
    Restore only these parts: All (default), Instructions, Settings, Skills, Plugins, Sessions,
    Desktop, Other. Omit to choose interactively.
.PARAMETER Latest
    Use the newest backup without asking which one.
.PARAMETER Mode
    Replace (default) or Merge.
.PARAMETER DryRun
    Show what would change; change nothing.
.PARAMETER Force
    Do not ask for confirmation.
.PARAMETER NoSafetyBackup
    Skip the pre-restore backup (not recommended).
.PARAMETER ExtractTo
    Only verify and extract the zip into this folder for inspection.
.PARAMETER List
    Show existing backups and exit.
.PARAMETER NoOnline
    Do not look for online backups in the private GitHub repository.
.EXAMPLE
    .\Restore-Claude.ps1 -Latest -DryRun
#>
#Requires -Version 7.2
[CmdletBinding()]
param(
    [string]$BackupFile,
    [switch]$Latest,
    [ValidateSet('Replace', 'Merge')][string]$Mode = 'Replace',
    [ValidateSet('All', 'Instructions', 'Settings', 'Skills', 'Plugins', 'Sessions', 'Desktop', 'Other')][string[]]$Parts,
    [switch]$DryRun,
    [switch]$Force,
    [switch]$NoSafetyBackup,
    [string]$ExtractTo,
    [switch]$List,
    [switch]$NoOnline
)
. (Join-Path $PSScriptRoot 'ClaudeBackup.Common.ps1')
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# Option 1: which backup. Lists backups on this PC and, when online backups are set up, the ones
# in the private GitHub repository. An online-only backup is downloaded and checked first.
function Select-Backup {
    $local = @(Get-BackupFiles)
    if ($BackupFile) {
        $p = if ([System.IO.Path]::IsPathRooted($BackupFile)) { $BackupFile } else { Join-Path $script:BackupDir $BackupFile }
        if (Test-Path -LiteralPath $p) { return (Resolve-Path -LiteralPath $p).Path }
        if (-not $NoOnline -and (Get-CloudStatus).Ready) {
            $tag = [System.IO.Path]::GetFileNameWithoutExtension((Split-Path -Leaf $BackupFile))
            if (@(Get-CloudBackups | Where-Object Tag -eq $tag).Count -eq 1) { return Save-CloudBackup $tag }
        }
        throw "Backup not found: $p"
    }
    $online = @()
    if (-not $NoOnline) {
        try {
            $cs = Get-CloudStatus
            if ($cs.Ready) { $online = @(Get-CloudBackups) } elseif ($cs.Repo -or $cs.Reason) { Write-Info "Online backups: not available ($($cs.Reason))." }
        } catch { Write-Warn2 "Online backups could not be listed: $($_.Exception.Message)" }
    }
    $onlineTags = [System.Collections.Generic.HashSet[string]]::new([string[]]@($online | ForEach-Object Tag), [StringComparer]::OrdinalIgnoreCase)
    $localNames = [System.Collections.Generic.HashSet[string]]::new([string[]]@($local | ForEach-Object Name), [StringComparer]::OrdinalIgnoreCase)
    $entries = @(
        foreach ($l in $local) {
            $t = [System.IO.Path]::GetFileNameWithoutExtension($l.Name)
            [pscustomobject]@{ Name = $l.Name; Size = $l.Length; Path = $l.FullName; Tag = $t; Where = $(if ($onlineTags.Contains($t)) { 'this PC + online' } else { 'this PC' }) }
        }
        foreach ($o in $online) {
            if ($localNames.Contains($o.Name)) { continue }
            [pscustomobject]@{ Name = $o.Name; Size = $o.Size; Path = $null; Tag = $o.Tag; Where = 'online' }
        }
    ) | Sort-Object Name -Descending
    $entries = @($entries)
    if ($entries.Count -eq 0) { throw "No backups found on this PC ($script:BackupDir)$(if ($online.Count -eq 0 -and -not $NoOnline) { ' or online' })." }
    $pick = $null
    if ($Latest) { $pick = $entries[0] }
    else {
        Write-Host ''
        for ($i = 0; $i -lt $entries.Count; $i++) {
            Write-Host ('  [{0,2}] {1}  ({2})  [{3}]' -f ($i + 1), $entries[$i].Name, (Format-Size $entries[$i].Size), $entries[$i].Where)
        }
        $ans = Read-Host "`nBackup number to restore (Enter = 1, newest; Q = quit)"
        if ($ans -match '^[qQ]') { Stop-Cancelled }
        if (-not $ans) { $ans = '1' }
        $n = 0
        if (-not [int]::TryParse($ans, [ref]$n) -or $n -lt 1 -or $n -gt $entries.Count) { throw "Invalid choice: $ans" }
        $pick = $entries[$n - 1]
    }
    if ($pick.Path) { return $pick.Path }
    return Save-CloudBackup $pick.Tag
}

# Which parts to restore: -Parts, or a prompt that shows how many files each part has in this backup.
function Select-Parts($Manifest) {
    $names = @($script:RestoreParts.Keys)
    if ($Parts) {
        if ($Parts -contains 'All') { return @('All') }
        return @($Parts | Select-Object -Unique)
    }
    if ($Force) { return @('All') }
    $counts = @{}
    foreach ($f in $Manifest.files) {
        if (Test-AuthFile $f.root $f.rel) { continue }
        $p = Get-RestorePart $f.root $f.rel
        $counts[$p] = 1 + $(if ($counts.ContainsKey($p)) { $counts[$p] } else { 0 })
    }
    Write-Host ''
    Write-Host 'What do you want to restore from this backup?'
    Write-Host '  [A] Everything (default)'
    for ($i = 0; $i -lt $names.Count; $i++) {
        $d = $script:RestoreParts[$names[$i]]
        $c = if ($counts.ContainsKey($names[$i])) { $counts[$names[$i]] } else { 0 }
        Write-Host ('  [{0}] {1,-13} {2,7} files  {3}' -f ($i + 1), $d.Label, $c, $d.Desc)
    }
    $ans = "$(Read-Host 'Enter A, or part numbers separated by commas, for example 1,3 (Q = quit)')".Trim()
    if ($ans -match '^[qQ]') { Stop-Cancelled }
    if (-not $ans -or $ans -match '^[aA]') { return @('All') }
    $chosen = [System.Collections.Generic.List[string]]::new()
    foreach ($tok in ($ans -split '[,\s]+' | Where-Object { $_ })) {
        $n = 0
        if (-not [int]::TryParse($tok, [ref]$n) -or $n -lt 1 -or $n -gt $names.Count) { throw "Invalid part number: $tok" }
        if (-not $chosen.Contains($names[$n - 1])) { $chosen.Add($names[$n - 1]) }
    }
    return @($chosen)
}

function Copy-EntryToFile([System.IO.Compression.ZipArchiveEntry]$Entry, [string]$Dest) {
    $dir = Split-Path -Parent $Dest
    if (-not (Test-Path -LiteralPath $dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
    if (Test-Path -LiteralPath $Dest) { Remove-FileForce $Dest }
    $in = $Entry.Open()
    try {
        $out = [System.IO.File]::Open($Dest, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        try { $in.CopyTo($out, 1MB) } finally { $out.Dispose() }
    } finally { $in.Dispose() }
    try { [System.IO.File]::SetLastWriteTime($Dest, $Entry.LastWriteTime.DateTime) } catch { }
}

try {
    if ($List) {
        & (Join-Path $PSScriptRoot 'Backup-Claude.ps1') -List
        exit 0
    }
    $zipPath = Select-Backup
    Write-Step "Verifying $(Split-Path -Leaf $zipPath)"
    $check = Test-BackupIntegrity $zipPath
    if ($check.Problems.Count -gt 0) {
        $check.Problems | Select-Object -First 20 | ForEach-Object { Write-Warn2 $_ }
        throw "Backup is damaged ($($check.Problems.Count) problems). Nothing was changed."
    }
    $m = $check.Manifest
    Write-Ok "OK: $($m.fileCount) files, $(Format-Size $m.totalBytes), made $($m.created) on $($m.computer) (mode $($m.mode), Claude closed: $($m.claudeClosed))"
    if ($m.skipped.Count -gt 0) { Write-Warn2 "$($m.skipped.Count) files were locked during that backup and are not in it." }
    $denied = $m.PSObject.Properties['inaccessible']
    if ($denied -and @($denied.Value).Count -gt 0) { Write-Warn2 "$(@($denied.Value).Count) access-denied folders were not in that backup; restore leaves them as they are." }

    # --- Extract-only mode ---------------------------------------------------------------
    if ($ExtractTo) {
        $dest = [System.IO.Path]::GetFullPath($ExtractTo)
        if ((Test-Path -LiteralPath $dest) -and @(Get-ChildItem -LiteralPath $dest -Force).Count -gt 0) { throw "ExtractTo folder is not empty: $dest" }
        Write-Step "Extracting to $dest"
        $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            foreach ($f in $m.files) { Copy-EntryToFile $zip.GetEntry($f.entry) (Join-Path $dest ($f.entry -replace '/', '\')) }
            Copy-EntryToFile $zip.GetEntry($script:ManifestName) (Join-Path $dest $script:ManifestName)
        } finally { $zip.Dispose() }
        Write-Host "Extracted $($m.fileCount) files to $dest" -ForegroundColor Green
        exit 0
    }

    # --- What to restore -----------------------------------------------------------------
    $sel = @(Select-Parts $m)
    $all = $sel -contains 'All'
    $selSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$sel, [StringComparer]::OrdinalIgnoreCase)
    $partText = if ($all) { 'everything' } else { ($sel | ForEach-Object { $script:RestoreParts[$_].Label }) -join ', ' }
    Write-Ok "Restoring: $partText"

    # --- Safety checks -------------------------------------------------------------------
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($m.userSid -ne $sid) {
        Write-Warn2 "This backup was made by another Windows user ($($m.user) on $($m.computer))."
    }
    if (-not $DryRun) { [void](Assert-ClaudeClosed) }

    # --- Plan ----------------------------------------------------------------------------
    $full = $m.mode -eq 'full'
    $plan = foreach ($r in $m.roots) {
        $target = Resolve-RootPath $r.id
        $files = @($m.files | Where-Object { $_.root -eq $r.id })
        $inBackup = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($f in $files) { [void]$inBackup.Add($f.rel) }
        # Files that were locked during the backup are unknown, not absent: never delete them.
        $prefix = "$($r.id)/"
        foreach ($s in @($m.skipped)) {
            if ($s.entry.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { [void]$inBackup.Add(($s.entry.Substring($prefix.Length) -replace '/', '\')) }
        }
        # Sign-in files are never restored (older backups may still contain them).
        $write = @($files | Where-Object { -not (Test-AuthFile $r.id $_.rel) -and ($all -or $selSet.Contains((Get-RestorePart $r.id $_.rel))) })
        $delete = @()
        if ($Mode -eq 'Replace') {
            $rootObj = [pscustomobject]@{ Id = $r.id; Path = $target; Type = $r.type; Pattern = $r.pattern }
            $delete = @(Get-RootFiles $rootObj $full | Where-Object { -not $inBackup.Contains($_.Rel) -and -not (Test-AuthFile $r.id $_.Rel) -and ($all -or $selSet.Contains((Get-RestorePart $r.id $_.Rel))) })
        }
        $json = @($write | Where-Object { $null -ne (Get-AuthJsonKeys $r.id $_.rel) })
        Write-Info ('{0,-40} write {1,6}   delete {2,6}' -f $r.id, $write.Count, $delete.Count)
        [pscustomobject]@{ Id = $r.id; Type = $r.type; Target = $target; Write = $write; Delete = $delete; Json = $json }
    }
    $nWrite = Get-Total ($plan | ForEach-Object { $_.Write.Count })
    $nDelete = Get-Total ($plan | ForEach-Object { $_.Delete.Count })
    Write-Host ''
    Write-Host "Restore plan ($Mode, $partText): write $nWrite files, delete $nDelete files. Your current login is kept."
    if ($DryRun) {
        foreach ($p in $plan) { foreach ($d in ($p.Delete | Select-Object -First 10)) { Write-Info "  would delete $($p.Id)\$($d.Rel)" } }
        Write-Host 'Dry run: nothing was changed.' -ForegroundColor Green
        exit 0
    }
    if (-not $Force) {
        $ans = Read-Host 'Type RESTORE to continue'
        if ($ans -cne 'RESTORE') { Stop-Cancelled }
    }

    # --- Safety backup -------------------------------------------------------------------
    if (-not $NoSafetyBackup) {
        Write-Step 'Safety backup of the current state'
        $safety = New-ClaudeBackup -Label 'pre-restore'
        Write-Ok "Saved $($safety.Path)"
    }

    # --- Capture current sign-in values that live inside JSON files ------------------------
    $captured = @{}
    foreach ($p in $plan) {
        foreach ($j in $p.Json) {
            $path = Join-Path $p.Target $j.rel
            $captured["$($p.Id)|$($j.rel)"] = Get-JsonKeys $path (Get-AuthJsonKeys $p.Id $j.rel)
        }
    }

    # --- Apply ---------------------------------------------------------------------------
    $errors = [System.Collections.Generic.List[string]]::new()
    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        foreach ($p in $plan) {
            Write-Step "Restoring $($p.Id) -> $($p.Target)"
            foreach ($d in $p.Delete) {
                try { Remove-FileForce (Join-Path $p.Target $d.Rel) } catch { $errors.Add("delete $($p.Id)\$($d.Rel): $($_.Exception.Message)") }
            }
            foreach ($f in $p.Write) {
                try { Copy-EntryToFile $zip.GetEntry($f.entry) (Join-Path $p.Target $f.rel) } catch { $errors.Add("write $($f.entry): $($_.Exception.Message)") }
            }
            foreach ($j in $p.Json) {
                # Keep the current sign-in state exactly: current values, or none when signed out
                # (tokens from the backup cannot be decrypted without the backup's Local State).
                $vals = $captured["$($p.Id)|$($j.rel)"]
                try { Set-JsonKeys (Join-Path $p.Target $j.rel) $vals (Get-AuthJsonKeys $p.Id $j.rel) } catch { $errors.Add("sign-in keys $($p.Id)\$($j.rel): $($_.Exception.Message)") }
            }
            if ($all -and $Mode -eq 'Replace' -and $p.Type -eq 'Dir') { Remove-EmptyDirs $p.Target }
            elseif ($p.Type -eq 'Dir') {
                # Partial restore: remove only folders that this restore's deletions left empty.
                $rootFull = [System.IO.Path]::GetFullPath($p.Target).TrimEnd([char]92)
                foreach ($d in $p.Delete) {
                    $dir = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath((Join-Path $p.Target $d.Rel)))
                    while ($dir -and $dir.Length -gt $rootFull.Length -and (Test-Path -LiteralPath $dir)) {
                        try { if ([System.IO.Directory]::EnumerateFileSystemEntries($dir).GetEnumerator().MoveNext()) { break } } catch { break }
                        try { [System.IO.Directory]::Delete($dir) } catch { break }
                        $dir = [System.IO.Path]::GetDirectoryName($dir)
                    }
                }
            }
        }
    } finally { $zip.Dispose() }

    $result = if ($errors.Count -eq 0) { 'ok' } else { 'partial' }
    Add-History @{ action = 'restore'; file = (Split-Path -Leaf $zipPath); mode = $Mode; parts = $sel; written = $nWrite; deleted = $nDelete; errors = $errors.Count; result = $result }
    Write-Host ''
    if ($errors.Count -gt 0) {
        $errors | Select-Object -First 20 | ForEach-Object { Write-Warn2 $_ }
        Write-Host "Restore finished with $($errors.Count) errors. To roll back, restore the pre-restore backup." -ForegroundColor Red
        exit 1
    }
    Write-Host 'Restore complete. Start Claude.' -ForegroundColor Green
    exit 0
} catch [System.OperationCanceledException] {
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    exit 2
} catch {
    Write-Host ''
    Write-Host "RESTORE FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
    try { Add-History @{ action = 'restore'; file = $BackupFile; result = 'failed'; error = $_.Exception.Message } } catch { }
    exit 1
}
