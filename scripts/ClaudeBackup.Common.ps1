# Claude Desktop Backup Manager
# Copyright 2026 Mark Jommer (https://github.com/Jopy-Dev/claude-desktop-backup)
# Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE.
# Derivative works must keep this notice and the NOTICE file (Apache-2.0 Section 4).
# SPDX-License-Identifier: Apache-2.0

#Requires -Version 7.2
# Shared helpers for Backup-Claude.ps1, Restore-Claude.ps1 and Reset-Claude.ps1.
# Layout verified 2026-12 against Claude Desktop 18.35363.2.0 (MSIX, Windows 11):
#   %USERPROFILE%\.claude                          Claude Code config, CLAUDE.md, settings, skills, hooks, plugins, projects
#   %USERPROFILE%\.claude.json*                    Claude Code global state (onboarding, MCP servers, account metadata)
#   %LOCALAPPDATA%\Claude-Data\claude_<family>     Claude Desktop user data (settings, sign-in, Cowork, Code sessions)
#   %APPDATA%\Claude, %APPDATA%\Claude-3p, %LOCALAPPDATA%\Claude*    legacy / third-party-mode folders and logs

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ToolVersion  = '1.2.0'
$script:ProjectRoot  = Split-Path -Parent $PSScriptRoot
$script:BackupDir    = Join-Path $script:ProjectRoot 'backups'
$script:HistoryFile  = Join-Path $script:BackupDir 'history.jsonl'
$script:ManifestName = '_manifest.json'

# Chromium / Electron cache folders: skipped by default (any depth), included with -Full.
$script:CacheDirNames = @(
    'Cache', 'Code Cache', 'GPUCache', 'GrShaderCache', 'ShaderCache', 'DawnGraphiteCache',
    'DawnWebGPUCache', 'GPUPersistentCache', 'Shared Dictionary', 'Crashpad', 'logs', 'sentry'
)
# App-managed runtime downloads (Cowork VM image, bundled Claude Code binaries): never backed up.
# The app downloads them again when they are missing.
$script:RuntimeDirNames = @('vm_bundles', 'claude-code', 'claude-code-vm', 'claude-code-spare', 'downloads-under-way')
# Lock files that only exist while the app runs.
$script:LockFileNames = @('lockfile', 'SingletonLock', 'SingletonCookie', 'SingletonSocket', 'LOCK')

# Sign-in material is NEVER written into a backup (user decision 2026-12-08: after a restore
# you sign in again if needed). Restore never deletes or overwrites the current copies; soft reset
# keeps them, hard reset deletes them. Paths are relative to the root they belong to.
$script:AuthFiles = @{
    # Claude Code CLI login + MCP server logins (plain text)
    'home-claude'  = @('.credentials.json')
    # Desktop encryption key for its saved login, and device / remote-control registrations
    'desktop-data' = @('Local State', 'ant-device-registry.json', 'remote-control-state.json')
}
# Local access keys of running Claude Code processes (-like patterns). Short-lived, not the
# account login, but keys all the same: never backed up.
$script:AuthPatterns = @{
    'home-claude' = @('daemon\*.key', 'sessions\*.key')
}
# Browser cookie stores (login sessions), at any depth of the Desktop data folder.
$script:AuthLeafNames = @('Cookies', 'Cookies-journal')
# JSON files that mix settings with sign-in values. The backup stores them with these keys
# removed; restore writes the current values back in. Rel is matched with -like.
$script:AuthJsonRules = @(
    @{ Kind = 'desktop-data';     Rel = 'config.json';            Keys = @('oauth:tokenCache', 'oauth:tokenCacheV2', 'lastKnownAccountUuid'); Restore = $true }
    @{ Kind = 'home-claude-json'; Rel = '.claude.json';           Keys = @('oauthAccount', 'primaryApiKey'); Restore = $true }
    @{ Kind = 'home-claude';      Rel = '.claude.json';           Keys = @('oauthAccount', 'primaryApiKey'); Restore = $true }
    @{ Kind = 'home-claude-json'; Rel = '.claude.json?*';         Keys = @('oauthAccount', 'primaryApiKey'); Restore = $false }
    @{ Kind = 'home-claude';      Rel = 'backups\.claude.json*'; Keys = @('oauthAccount', 'primaryApiKey'); Restore = $false }
)

function Write-Step([string]$Text) { Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host "    $Text" -ForegroundColor Green }
function Write-Warn2([string]$Text){ Write-Host "    WARNING: $Text" -ForegroundColor Yellow }
function Write-Info([string]$Text) { Write-Host "    $Text" }

# Sum of numbers, or of one property; 0 for no input (Measure-Object returns nothing then).
function Get-Total($Items, [string]$Property) {
    [long]$t = 0
    foreach ($i in $Items) { if ($null -ne $i) { $t += [long]$(if ($Property) { $i.$Property } else { $i }) } }
    return $t
}

function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1GB) { return '{0:N2} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N1} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N1} KB' -f ($Bytes / 1KB) }
    return "$Bytes B"
}

function Get-RootKind([string]$RootId) { return ($RootId -split '@')[0] }

# Every place Claude Desktop / Claude Code keeps per-user data. Resolved from the current
# user's environment, so a backup restores to the same places for the same Windows user.
function Get-BackupRoots {
    $roots = [System.Collections.Generic.List[object]]::new()
    $roots.Add([pscustomobject]@{ Id = 'home-claude'; Path = Join-Path $env:USERPROFILE '.claude'; Type = 'Dir'; Pattern = $null; FullOnly = $false })
    $roots.Add([pscustomobject]@{ Id = 'home-claude-json'; Path = $env:USERPROFILE; Type = 'Files'; Pattern = '.claude.json*'; FullOnly = $false })
    $dataBase = Join-Path $env:LOCALAPPDATA 'Claude-Data'
    if (Test-Path -LiteralPath $dataBase) {
        foreach ($d in Get-ChildItem -LiteralPath $dataBase -Directory -Force -Filter 'claude_*') {
            $roots.Add([pscustomobject]@{ Id = "desktop-data@$($d.Name)"; Path = $d.FullName; Type = 'Dir'; Pattern = $null; FullOnly = $false })
        }
    }
    $roots.Add([pscustomobject]@{ Id = 'roaming-claude';    Path = Join-Path $env:APPDATA 'Claude';    Type = 'Dir'; Pattern = $null; FullOnly = $false })
    $roots.Add([pscustomobject]@{ Id = 'roaming-claude-3p'; Path = Join-Path $env:APPDATA 'Claude-3p'; Type = 'Dir'; Pattern = $null; FullOnly = $false })
    $roots.Add([pscustomobject]@{ Id = 'local-claude-3p';   Path = Join-Path $env:LOCALAPPDATA 'Claude-3p'; Type = 'Dir'; Pattern = $null; FullOnly = $false })
    $roots.Add([pscustomobject]@{ Id = 'local-claude-nest-3p'; Path = Join-Path $env:LOCALAPPDATA 'Claude Nest-3p'; Type = 'Dir'; Pattern = $null; FullOnly = $false })
    $roots.Add([pscustomobject]@{ Id = 'local-claude-logs'; Path = Join-Path $env:LOCALAPPDATA 'Claude'; Type = 'Dir'; Pattern = $null; FullOnly = $true })
    $roots.Add([pscustomobject]@{ Id = 'claude-cli-cache';  Path = Join-Path $env:LOCALAPPDATA 'claude-cli-nodejs'; Type = 'Dir'; Pattern = $null; FullOnly = $true })
    return $roots
}

# Resolve a root id from a manifest to a path on this machine.
function Resolve-RootPath([string]$RootId) {
    $kind = Get-RootKind $RootId
    switch ($kind) {
        'home-claude'          { return Join-Path $env:USERPROFILE '.claude' }
        'home-claude-json'     { return $env:USERPROFILE }
        'desktop-data'         { return Join-Path (Join-Path $env:LOCALAPPDATA 'Claude-Data') (($RootId -split '@', 2)[1]) }
        'roaming-claude'       { return Join-Path $env:APPDATA 'Claude' }
        'roaming-claude-3p'    { return Join-Path $env:APPDATA 'Claude-3p' }
        'local-claude-3p'      { return Join-Path $env:LOCALAPPDATA 'Claude-3p' }
        'local-claude-nest-3p' { return Join-Path $env:LOCALAPPDATA 'Claude Nest-3p' }
        'local-claude-logs'    { return Join-Path $env:LOCALAPPDATA 'Claude' }
        'claude-cli-cache'     { return Join-Path $env:LOCALAPPDATA 'claude-cli-nodejs' }
        default                { throw "Unknown root id in backup: $RootId" }
    }
}

# True when a relative path (backslash separated) is outside the backup scope.
function Test-Excluded([string]$RootId, [string]$Rel, [bool]$Full) {
    $parts = $Rel -split '\\'
    $leaf = $parts[-1]
    if ($script:LockFileNames -contains $leaf) { return $true }
    if ((Get-RootKind $RootId) -eq 'desktop-data') {
        if ($parts.Count -gt 1 -and $script:RuntimeDirNames -contains $parts[0]) { return $true }
        if (-not $Full) {
            for ($i = 0; $i -lt $parts.Count - 1; $i++) {
                if ($script:CacheDirNames -contains $parts[$i]) { return $true }
            }
        }
    }
    return $false
}

# Folders that could not be listed (access denied) during the last scans; reported, never fatal.
$script:DeniedPaths = [System.Collections.Generic.List[string]]::new()

# Files of one root, without following junctions or symbolic links. Folders that deny access
# are added to $script:DeniedPaths and skipped.
function Get-RootFiles($Root, [bool]$Full) {
    $out = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $Root.Path)) { return $out }
    $opt = [System.IO.EnumerationOptions]::new()
    $opt.AttributesToSkip = 0
    $opt.IgnoreInaccessible = $false
    $opt.RecurseSubdirectories = $false
    $opt.MatchType = [System.IO.MatchType]::Win32
    $base = $Root.Path.TrimEnd('\') + '\'
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($Root.Path)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $pattern = if ($Root.Type -eq 'Files') { $Root.Pattern } else { '*' }
        try {
            $entries = @([System.IO.DirectoryInfo]::new($dir).GetFileSystemInfos($pattern, $opt))
        } catch [System.UnauthorizedAccessException], [System.Security.SecurityException] {
            if (-not $script:DeniedPaths.Contains($dir)) { $script:DeniedPaths.Add($dir) }
            continue
        }
        foreach ($e in $entries) {
            if ($e.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
            if ($e -is [System.IO.DirectoryInfo]) {
                if ($Root.Type -ne 'Files') { $stack.Push($e.FullName) }
                continue
            }
            $rel = $e.FullName.Substring($base.Length)
            if (Test-Excluded $Root.Id $rel $Full) { continue }
            $out.Add([pscustomobject]@{ Rel = $rel; FullName = $e.FullName; Length = $e.Length; LastWriteTime = $e.LastWriteTime })
        }
    }
    return $out
}

# Remove the explicit DENY entries of one folder or file (inherited ones disappear with their parent's).
# Works without admin rights when you own the item: the owner can always read and change its permissions.
# Returns the original permissions (SDDL) so the change is recorded in the history.
function Unlock-DeniedPath([string]$Path) {
    $acl = Get-Acl -LiteralPath $Path
    $before = $acl.Sddl
    $sids = @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) |
        Where-Object { $_.AccessControlType -eq 'Deny' } | ForEach-Object { $_.IdentityReference.Value } | Select-Object -Unique)
    foreach ($sid in $sids) {
        $out = & icacls.exe $Path /remove:d "*$sid" /Q 2>&1
        if ($LASTEXITCODE -ne 0) { throw "icacls could not remove the DENY entry for $sid on ${Path}: $out" }
    }
    return [pscustomobject]@{ path = $Path; removedDenySids = $sids; sddlBefore = $before }
}

# Scan all roots, unlock every access-denied folder, and rescan until none is left (nested locks).
# Returns the unlocked items; folders that stay locked remain in $script:DeniedPaths.
function Unlock-AllDeniedPaths {
    $done = [System.Collections.Generic.List[object]]::new()
    $failed = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    for ($round = 1; $round -le 20; $round++) {
        $script:DeniedPaths.Clear()
        foreach ($r in Get-BackupRoots) { [void](Get-RootFiles $r $true) }
        $todo = @($script:DeniedPaths | Where-Object { -not $failed.Contains($_) })
        if ($todo.Count -eq 0) { break }
        foreach ($p in $todo) {
            try {
                $u = Unlock-DeniedPath $p
                $done.Add($u)
                Write-Info "unlocked (DENY removed): $p"
            } catch {
                [void]$failed.Add($p)
                Write-Warn2 "could not unlock ${p}: $($_.Exception.Message)"
            }
        }
    }
    return $done
}

# True when Path is a denied folder or one of its parent folders.
function Test-OnDeniedPath([string]$Path) {
    foreach ($d in $script:DeniedPaths) {
        if ($d -ieq $Path -or $d.StartsWith($Path.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# Parts a restore can be limited to. Every backed-up file belongs to exactly one part: the first
# part with a matching rule wins (Kind = root kind, Rel = -like pattern on the relative path).
$script:RestoreParts = [ordered]@{
    Instructions = @{ Label = 'Instructions';  Desc = 'CLAUDE.md'; Rules = @(
        @{ Kind = 'home-claude'; Rel = 'CLAUDE.md*' }) }
    Settings     = @{ Label = 'Settings';      Desc = 'settings.json, hooks, Claude Code MCP servers and project settings (.claude.json)'; Rules = @(
        @{ Kind = 'home-claude'; Rel = 'settings*.json*' }
        @{ Kind = 'home-claude'; Rel = 'hooks\*' }
        @{ Kind = 'home-claude'; Rel = 'keybindings.json' }
        @{ Kind = 'home-claude'; Rel = '.claude.json' }
        @{ Kind = 'home-claude-json'; Rel = '*' }) }
    Skills       = @{ Label = 'Skills';        Desc = 'skills'; Rules = @(
        @{ Kind = 'home-claude'; Rel = 'skills\*' }) }
    Plugins      = @{ Label = 'Plugins';       Desc = 'plugins, agents, commands, output styles'; Rules = @(
        @{ Kind = 'home-claude'; Rel = 'plugins\*' }
        @{ Kind = 'home-claude'; Rel = 'agents\*' }
        @{ Kind = 'home-claude'; Rel = 'commands\*' }
        @{ Kind = 'home-claude'; Rel = 'output-styles\*' }) }
    Sessions     = @{ Label = 'Sessions';      Desc = 'Claude Code sessions, chat history, project memory, Cowork tasks'; Rules = @(
        @{ Kind = 'home-claude'; Rel = 'projects\*' }
        @{ Kind = 'home-claude'; Rel = 'file-history\*' }
        @{ Kind = 'home-claude'; Rel = 'history.jsonl' }
        @{ Kind = 'home-claude'; Rel = 'todos\*' }
        @{ Kind = 'home-claude'; Rel = 'plans\*' }
        @{ Kind = 'desktop-data'; Rel = 'claude-code-sessions\*' }
        @{ Kind = 'desktop-data'; Rel = 'local-agent-mode-sessions\*' }
        @{ Kind = 'desktop-data'; Rel = 'git-worktrees.json' }
        @{ Kind = 'desktop-data'; Rel = 'side-session-notes\*' }) }
    Desktop      = @{ Label = 'Desktop app';   Desc = 'Desktop MCP servers, extensions, app preferences'; Rules = @(
        @{ Kind = 'desktop-data'; Rel = '*' }
        @{ Kind = 'roaming-claude'; Rel = '*' }
        @{ Kind = 'roaming-claude-3p'; Rel = '*' }
        @{ Kind = 'local-claude-3p'; Rel = '*' }
        @{ Kind = 'local-claude-nest-3p'; Rel = '*' }
        @{ Kind = 'local-claude-logs'; Rel = '*' }
        @{ Kind = 'claude-cli-cache'; Rel = '*' }) }
    Other        = @{ Label = 'Other';         Desc = 'other Claude Code files (caches, stats, its own backups)'; Rules = @(
        @{ Kind = 'home-claude'; Rel = '*' }) }
}

# Name of the restore part a file belongs to.
function Get-RestorePart([string]$RootId, [string]$Rel) {
    $kind = Get-RootKind $RootId
    foreach ($name in $script:RestoreParts.Keys) {
        foreach ($r in $script:RestoreParts[$name].Rules) {
            if ($r.Kind -eq $kind -and $Rel -like $r.Rel) { return $name }
        }
    }
    return 'Other'
}

# True for a file that holds sign-in material: never backed up, never touched by restore.
function Test-AuthFile([string]$RootId, [string]$Rel) {
    $kind = Get-RootKind $RootId
    $list = $script:AuthFiles[$kind]
    if ($null -ne $list) { foreach ($a in $list) { if ($Rel -ieq $a) { return $true } } }
    $pats = $script:AuthPatterns[$kind]
    if ($null -ne $pats) { foreach ($p in $pats) { if ($Rel -like $p) { return $true } } }
    if ($kind -eq 'desktop-data' -and $script:AuthLeafNames -contains ($Rel -split '\\')[-1]) { return $true }
    return $false
}

# Sign-in keys to strip from this JSON file in a backup, or $null.
function Get-StripJsonKeys([string]$RootId, [string]$Rel) {
    $kind = Get-RootKind $RootId
    foreach ($r in $script:AuthJsonRules) { if ($r.Kind -eq $kind -and $Rel -like $r.Rel) { return $r.Keys } }
    return $null
}

# Sign-in keys whose current values restore writes back into this JSON file, or $null.
function Get-AuthJsonKeys([string]$RootId, [string]$Rel) {
    $kind = Get-RootKind $RootId
    foreach ($r in $script:AuthJsonRules) { if ($r.Restore -and $r.Kind -eq $kind -and $Rel -like $r.Rel) { return $r.Keys } }
    return $null
}

# The file's bytes with the given top-level JSON keys removed.
function Get-StrippedJsonBytes([string]$Path, [string[]]$Keys) {
    $node = Read-JsonNode $Path
    $obj = $node.AsObject()
    foreach ($k in $Keys) { [void]$obj.Remove($k) }
    $o = [System.Text.Json.JsonSerializerOptions]::new()
    $o.WriteIndented = $true
    $o.Encoder = [System.Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
    return , [System.Text.UTF8Encoding]::new($false).GetBytes($node.ToJsonString($o))
}

# Claude Desktop (MSIX) and any claude.exe started from its data folder or a terminal.
# PowerShell unrolls the array a function returns, so "none" arrives as $null: callers must
# wrap the call in @(...) before using .Count (Set-StrictMode rejects $null.Count).
function Get-ClaudeProcesses {
    @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessName -ieq 'claude' -or
        ($_.Path -and ($_.Path -like '*\WindowsApps\Claude_*' -or $_.Path -like "$env:LOCALAPPDATA\Claude-Data\*"))
    })
}

function Assert-ClaudeClosed([switch]$AllowRunning) {
    $procs = @(Get-ClaudeProcesses)
    if ($procs.Count -eq 0) { return $true }
    if ($AllowRunning) {
        Write-Warn2 "Claude is running ($($procs.Count) processes). Files it has locked are skipped and listed."
        return $false
    }
    Write-Host ''
    Write-Host 'Claude is still running. Close it first:' -ForegroundColor Red
    Write-Host '  1. Right-click the Claude icon in the system tray (bottom right) and choose Quit.'
    Write-Host '  2. Close any terminal that runs "claude".'
    Write-Host '  3. Run this script again.'
    Write-Host ''
    $procs | Sort-Object Id | Format-Table Id, ProcessName, Path -AutoSize | Out-String -Width 220 | Write-Host
    throw 'Claude is running.'
}

function Add-History([hashtable]$Entry) {
    if (-not (Test-Path -LiteralPath $script:BackupDir)) { New-Item -ItemType Directory -Path $script:BackupDir | Out-Null }
    $o = [ordered]@{ time = (Get-Date).ToString('o'); tool = $script:ToolVersion }
    foreach ($k in $Entry.Keys) { $o[$k] = $Entry[$k] }
    ($o | ConvertTo-Json -Compress -Depth 5) | Add-Content -LiteralPath $script:HistoryFile -Encoding utf8
}

function Get-BackupFiles {
    if (-not (Test-Path -LiteralPath $script:BackupDir)) { return @() }
    @(Get-ChildItem -LiteralPath $script:BackupDir -File -Filter 'claude-backup_*.zip' | Sort-Object Name -Descending)
}

# The user said no at a confirmation prompt. Callers exit with code 2 and log nothing.
function Stop-Cancelled([string]$Message = 'Cancelled. Nothing was changed.') {
    throw [System.OperationCanceledException]::new($Message)
}

# "12-08-2026 11:55:29 AM UTC+08:00" in this PC's time zone.
function Format-StatusTime([DateTimeOffset]$Time) {
    $t = $Time.ToLocalTime()
    $sign = if ($t.Offset -lt [TimeSpan]::Zero) { '-' } else { '+' }
    return '{0} UTC{1}{2:hh\:mm}' -f $t.ToString('MM-dd-yyyy hh:mm:ss tt', [System.Globalization.CultureInfo]::InvariantCulture), $sign, $t.Offset.Duration()
}

# Newest user-facing entry of history.jsonl as "Last action <Action> <RESULT>: <time>".
function Get-LastActionText {
    if (-not (Test-Path -LiteralPath $script:HistoryFile)) { return 'Last action: none yet' }
    $lines = @(Get-Content -LiteralPath $script:HistoryFile -Encoding utf8 | Where-Object { $_.Trim() })
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        try { $e = $lines[$i] | ConvertFrom-Json -AsHashtable } catch { continue }
        if (-not $e.ContainsKey('action') -or -not $e.ContainsKey('time')) { continue }
        $name = switch ($e['action']) { 'backup' { 'Backup' } 'restore' { 'Restore' } 'reset' { 'Soft Reset' } default { [string]$e['action'] } }
        $result = switch ([string]$e['result']) { 'ok' { 'OK' } 'partial' { 'PARTIAL (see errors)' } 'failed' { 'FAILED' } default { ([string]$e['result']).ToUpper() } }
        $time = if ($e['time'] -is [DateTime]) { [DateTimeOffset]::new($e['time']) } else { [DateTimeOffset]::Parse([string]$e['time'], [System.Globalization.CultureInfo]::InvariantCulture) }
        return "Last action $name ${result}: $(Format-StatusTime $time)"
    }
    return 'Last action: none yet'
}

# Whether sign-in material is present on this PC (it may still be expired on the server).
function Get-SignInState {
    $cli = $false
    $cred = Join-Path $env:USERPROFILE '.claude\.credentials.json'
    if (Test-Path -LiteralPath $cred) { try { $cli = (Get-JsonKeys $cred @('claudeAiOauth')).Count -gt 0 } catch { $cli = $false } }
    $desktop = $false
    foreach ($r in Get-BackupRoots | Where-Object { (Get-RootKind $_.Id) -eq 'desktop-data' }) {
        $cfg = Join-Path $r.Path 'config.json'
        try { if ((Get-JsonKeys $cfg @('oauth:tokenCacheV2', 'oauth:tokenCache')).Count -gt 0 -and (Test-Path -LiteralPath (Join-Path $r.Path 'Local State'))) { $desktop = $true } } catch { }
    }
    return [pscustomobject]@{ Desktop = $desktop; Cli = $cli }
}

function Read-ZipManifest([System.IO.Compression.ZipArchive]$Zip) {
    $e = $Zip.GetEntry($script:ManifestName)
    if ($null -eq $e) { throw "Not a backup made by this tool: $($script:ManifestName) is missing." }
    $r = [System.IO.StreamReader]::new($e.Open())
    try { return ($r.ReadToEnd() | ConvertFrom-Json -Depth 10) } finally { $r.Dispose() }
}

function Get-StreamSha256([System.IO.Stream]$Stream) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToHexString($sha.ComputeHash($Stream)) } finally { $sha.Dispose() }
}

# Check every file entry against the size and SHA-256 recorded at backup time.
function Test-BackupIntegrity([string]$ZipPath) {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $m = Read-ZipManifest $zip
        $bad = [System.Collections.Generic.List[string]]::new()
        foreach ($f in $m.files) {
            $e = $zip.GetEntry($f.entry)
            if ($null -eq $e) { $bad.Add("missing: $($f.entry)"); continue }
            if ($e.Length -ne [long]$f.size) { $bad.Add("size: $($f.entry)"); continue }
            try {
                $s = $e.Open()
                try { $h = Get-StreamSha256 $s } finally { $s.Dispose() }
            } catch { $bad.Add("unreadable: $($f.entry)"); continue }
            if ($h -ne $f.sha256) { $bad.Add("hash: $($f.entry)") }
        }
        return [pscustomobject]@{ Manifest = $m; Problems = $bad }
    } finally { $zip.Dispose() }
}

# Parse / write JSON without changing dates, numbers or key order (System.Text.Json nodes).
function Read-JsonNode([string]$Path) {
    $text = [System.IO.File]::ReadAllText($Path)
    $opts = [System.Text.Json.JsonDocumentOptions]::new()
    $opts.AllowTrailingCommas = $true
    $opts.CommentHandling = [System.Text.Json.JsonCommentHandling]::Skip
    # Leading comma: return the node itself, not its enumerated properties.
    return , [System.Text.Json.Nodes.JsonNode]::Parse($text, $null, $opts)
}

function Write-JsonNode($Node, [string]$Path) {
    $o = [System.Text.Json.JsonSerializerOptions]::new()
    $o.WriteIndented = $true
    $o.Encoder = [System.Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
    $tmp = "$Path.tmp-$PID"
    [System.IO.File]::WriteAllText($tmp, $Node.ToJsonString($o), [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

# Keep only the listed top-level keys of a JSON object file.
function Limit-JsonKeys([string]$Path, [string[]]$Keep) {
    $node = Read-JsonNode $Path
    $obj = $node.AsObject()
    $names = @($obj | ForEach-Object { $_.Key })
    foreach ($n in $names) { if ($Keep -notcontains $n) { [void]$obj.Remove($n) } }
    Write-JsonNode $node $Path
}

# Copy the given top-level keys from captured values into a JSON file; remove keys absent in the capture.
function Set-JsonKeys([string]$Path, [hashtable]$Values, [string[]]$Keys) {
    $node = Read-JsonNode $Path
    $obj = $node.AsObject()
    foreach ($k in $Keys) {
        [void]$obj.Remove($k)
        if ($Values.ContainsKey($k)) { $obj[$k] = [System.Text.Json.Nodes.JsonNode]::Parse($Values[$k]) }
    }
    Write-JsonNode $node $Path
}

# Raw JSON text of the given top-level keys, keyed by name.
function Get-JsonKeys([string]$Path, [string[]]$Keys) {
    $vals = @{}
    if (-not (Test-Path -LiteralPath $Path)) { return $vals }
    $obj = (Read-JsonNode $Path).AsObject()
    foreach ($k in $Keys) {
        $v = $null
        if ($obj.TryGetPropertyValue($k, [ref]$v) -and $null -ne $v) { $vals[$k] = $v.ToJsonString() }
    }
    return $vals
}

function Remove-FileForce([string]$Path) {
    $fi = [System.IO.FileInfo]::new($Path)
    if (-not $fi.Exists) { return }
    if ($fi.Attributes -band [System.IO.FileAttributes]::ReadOnly) { $fi.Attributes = $fi.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) }
    $fi.Delete()
}

# Remove empty folders under a root (deepest first), never the root itself.
function Remove-EmptyDirs([string]$Root) {
    if (-not (Test-Path -LiteralPath $Root)) { return }
    $opt = [System.IO.EnumerationOptions]::new()
    $opt.RecurseSubdirectories = $true
    $opt.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
    $dirs = @([System.IO.DirectoryInfo]::new($Root).EnumerateDirectories('*', $opt) | Sort-Object { $_.FullName.Length } -Descending)
    foreach ($d in $dirs) {
        # A folder that denies listing is not known to be empty: leave it.
        try { $empty = -not [System.IO.Directory]::EnumerateFileSystemEntries($d.FullName).GetEnumerator().MoveNext() } catch { continue }
        if ($empty) {
            try { $d.Delete() } catch { Write-Warn2 "Could not remove empty folder $($d.FullName): $($_.Exception.Message)" }
        }
    }
}

# Create one verified zip. Returns a summary object. Used by backup, restore (safety copy) and reset.
function New-ClaudeBackup([string]$Label = 'manual', [switch]$Full, [switch]$AllowRunning, [int]$Keep = 0) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $closed = Assert-ClaudeClosed -AllowRunning:$AllowRunning
    if (-not (Test-Path -LiteralPath $script:BackupDir)) { New-Item -ItemType Directory -Path $script:BackupDir | Out-Null }

    $safeLabel = ($Label -replace '[^A-Za-z0-9._-]', '-').Trim('-')
    if (-not $safeLabel) { $safeLabel = 'manual' }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $zipPath = Join-Path $script:BackupDir "claude-backup_${stamp}_$safeLabel.zip"
    if (Test-Path -LiteralPath $zipPath) { throw "Backup already exists: $zipPath" }
    $partPath = "$zipPath.partial"

    Write-Step "Scanning Claude folders ($(if ($Full) { 'full' } else { 'settings + data, no caches' }))"
    $script:DeniedPaths.Clear()
    $roots = Get-BackupRoots | Where-Object { $Full -or -not $_.FullOnly }
    $plan = foreach ($r in $roots) {
        $files = @(Get-RootFiles $r ([bool]$Full))
        # Sign-in files are never backed up.
        $files = @($files | Where-Object { -not (Test-AuthFile $r.Id $_.Rel) })
        $bytes = Get-Total $files 'Length'
        Write-Info ('{0,-40} {1,7} files  {2,10}  {3}' -f $r.Id, $files.Count, (Format-Size $bytes), $(if (Test-Path -LiteralPath $r.Path) { $r.Path } else { "$($r.Path) (not found)" }))
        [pscustomobject]@{ Root = $r; Files = $files }
    }
    $total = Get-Total ($plan | ForEach-Object { $_.Files.Count })
    $totalBytes = Get-Total ($plan | ForEach-Object { $_.Files }) 'Length'
    $drive = [System.IO.DriveInfo]::new([System.IO.Path]::GetPathRoot($script:BackupDir))
    if ($drive.AvailableFreeSpace -lt $totalBytes + 512MB) {
        throw "Not enough free space on $($drive.Name): need about $(Format-Size ($totalBytes + 512MB)), have $(Format-Size $drive.AvailableFreeSpace)."
    }

    Write-Step "Writing $total files ($(Format-Size $totalBytes)) to $zipPath"
    $records = [System.Collections.Generic.List[object]]::new()
    $skipped = [System.Collections.Generic.List[object]]::new()
    # JSON files that hold sign-in keys but could not be parsed: left out rather than risk the keys.
    $withheld = [System.Collections.Generic.List[object]]::new()
    $fs = [System.IO.File]::Open($partPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    $zip = [System.IO.Compression.ZipArchive]::new($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    $n = 0
    try {
        foreach ($p in $plan) {
            foreach ($f in $p.Files) {
                $n++
                if ($n % 500 -eq 0) { Write-Progress -Activity 'Backing up Claude' -Status "$n / $total" -PercentComplete ([int](100 * $n / [math]::Max($total, 1))) }
                $entryName = '{0}/{1}' -f $p.Root.Id, ($f.Rel -replace '\\', '/')
                $strip = Get-StripJsonKeys $p.Root.Id $f.Rel
                if ($strip) {
                    try { $src = [System.IO.MemoryStream]::new([byte[]](Get-StrippedJsonBytes $f.FullName $strip)) }
                    catch { $withheld.Add([pscustomobject]@{ entry = $entryName; reason = 'holds sign-in keys and is not valid JSON' }); continue }
                } else {
                try {
                    $src = [System.IO.File]::Open($f.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
                } catch {
                    $ex = $_.Exception
                    if ($ex.InnerException) { $ex = $ex.InnerException }
                    $skipped.Add([pscustomobject]@{ entry = $entryName; reason = $ex.Message })
                    continue
                }
                }
                try {
                    $entry = $zip.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Optimal)
                    $lwt = $f.LastWriteTime
                    if ($lwt.Year -ge 1980 -and $lwt.Year -le 2107) { $entry.LastWriteTime = $lwt }
                    $es = $entry.Open()
                    $sha = [System.Security.Cryptography.SHA256]::Create()
                    $cs = [System.Security.Cryptography.CryptoStream]::new($es, $sha, [System.Security.Cryptography.CryptoStreamMode]::Write, $false)
                    try {
                        $src.CopyTo($cs, 1MB)
                        $cs.FlushFinalBlock()
                        $size = $src.Position
                    } finally { $cs.Dispose(); $es.Dispose() }
                    $records.Add([pscustomobject]@{ entry = $entryName; root = $p.Root.Id; rel = $f.Rel; size = $size; sha256 = [Convert]::ToHexString($sha.Hash); mtime = $lwt.ToString('o') })
                    $sha.Dispose()
                } finally { $src.Dispose() }
            }
        }
        $manifest = [ordered]@{
            format       = 'claude-desktop-backup'
            toolVersion  = $script:ToolVersion
            created      = (Get-Date).ToString('o')
            label        = $safeLabel
            mode         = $(if ($Full) { 'full' } else { 'default' })
            claudeClosed = $closed
            signIn       = 'excluded'
            computer     = $env:COMPUTERNAME
            user         = $env:USERNAME
            userSid      = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            appVersion   = $(try { [string](Get-AppxPackage -Name 'Claude' -ErrorAction Stop | Select-Object -First 1).Version } catch { 'unknown' })
            roots        = @($plan | ForEach-Object { [ordered]@{ id = $_.Root.Id; path = $_.Root.Path; type = $_.Root.Type; pattern = $_.Root.Pattern; files = $_.Files.Count } })
            fileCount    = $records.Count
            totalBytes   = Get-Total $records 'size'
            skipped      = $skipped
            withheld     = $withheld
            inaccessible = @($script:DeniedPaths)
            files        = $records
        }
        $me = $zip.CreateEntry($script:ManifestName, [System.IO.Compression.CompressionLevel]::Optimal)
        $w = [System.IO.StreamWriter]::new($me.Open(), [System.Text.UTF8Encoding]::new($false))
        try { $w.Write(($manifest | ConvertTo-Json -Depth 6)) } finally { $w.Dispose() }
    } catch {
        $zip.Dispose(); $fs.Dispose()
        Remove-Item -LiteralPath $partPath -Force -ErrorAction SilentlyContinue
        throw
    }
    $zip.Dispose(); $fs.Dispose()
    Write-Progress -Activity 'Backing up Claude' -Completed

    Write-Step 'Verifying backup (size + SHA-256 of every file)'
    $check = Test-BackupIntegrity $partPath
    if ($check.Problems.Count -gt 0) {
        $check.Problems | Select-Object -First 20 | ForEach-Object { Write-Warn2 $_ }
        throw "Verification failed for $($check.Problems.Count) files. The partial file was kept: $partPath"
    }
    Move-Item -LiteralPath $partPath -Destination $zipPath
    $zipSize = (Get-Item -LiteralPath $zipPath).Length
    Write-Ok "Verified: $($records.Count) files, $(Format-Size $manifest.totalBytes) -> $(Format-Size $zipSize) zip"
    Write-Ok 'Sign-in data is not included (login files left out, login keys removed from settings files).'
    if ($withheld.Count -gt 0) {
        Write-Warn2 "$($withheld.Count) settings files hold sign-in keys but are not valid JSON, so they were left out:"
        $withheld | ForEach-Object { Write-Info "  $($_.entry)" }
    }
    if ($skipped.Count -gt 0) {
        Write-Warn2 "$($skipped.Count) files could not be read (locked) and are NOT in this backup:"
        $skipped | Select-Object -First 15 | ForEach-Object { Write-Info "  $($_.entry)  [$($_.reason)]" }
    }
    if ($script:DeniedPaths.Count -gt 0) {
        Write-Warn2 "$($script:DeniedPaths.Count) folders deny access to your account and are NOT in this backup:"
        $script:DeniedPaths | ForEach-Object { Write-Info "  $_" }
    }
    Add-History @{ action = 'backup'; file = (Split-Path -Leaf $zipPath); label = $safeLabel; mode = $manifest.mode; files = $records.Count; bytes = $manifest.totalBytes; zipBytes = $zipSize; skipped = $skipped.Count; inaccessible = $script:DeniedPaths.Count; claudeClosed = $closed; result = 'ok' }

    if ($Keep -gt 0) {
        $old = @(Get-BackupFiles | Select-Object -Skip $Keep)
        foreach ($o in $old) { Remove-Item -LiteralPath $o.FullName -Force; Write-Info "Pruned old backup $($o.Name)" }
    }
    return [pscustomobject]@{ Path = $zipPath; Files = $records.Count; Bytes = $manifest.totalBytes; Skipped = $skipped.Count; Inaccessible = @($script:DeniedPaths); ClaudeClosed = $closed }
}

# Online backups (GitHub Releases in a private repository).
. (Join-Path $PSScriptRoot 'ClaudeCloud.ps1')
