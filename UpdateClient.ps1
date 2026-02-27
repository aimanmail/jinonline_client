# ============================================================
#  JinOnline Client Updater  v3.0
#  - Pulls patches from GitHub Releases (public repo)
#  - Also supports Google Drive & direct HTTP/HTTPS URLs
#  - Smart update: skips unchanged files (hash compare)
#  - SHA256 file integrity verification
#  - Download retry with configurable attempts
#  - Download progress indicator
#  - Backup & Rollback support
#  - Automatic old backup cleanup
#  - Patch history log (JSON)
#  - Compatible: Windows 7 / 8 / 10 / 11
# ============================================================

param(
    [string]$PatchUrl,        # Google Drive URL, file ID, or direct HTTP URL
    [switch]$AutoCheck,       # Check GitHub Releases for new patches
    [switch]$NoBackup,        # Skip file backup
    [switch]$Silent,          # Minimal output
    [switch]$Rollback,        # Rollback last patch
    [switch]$ShowHistory,     # Show applied patch history
    [switch]$CleanBackups,    # Remove old backups
    [int]$MaxRetries = 3,     # Download retry attempts
    [int]$KeepBackups = 5,    # Number of recent backups to keep
    [string]$ExpectedHash     # SHA256 hash to verify download
)

# --- Compatibility Checks (Windows 7 / 8 / 10 / 11) ---

# Require PowerShell 3.0 minimum (Win8 native, Win7 needs WMF 3.0+ update)
if ($PSVersionTable.PSVersion.Major -lt 3) {
    Write-Host ""
    Write-Host "  ERROR: PowerShell 3.0 or later is required." -ForegroundColor Red
    Write-Host "  Your version: $($PSVersionTable.PSVersion)" -ForegroundColor Red
    Write-Host ""
    Write-Host "  Windows 7 users: Install WMF 5.1 from Microsoft:" -ForegroundColor Yellow
    Write-Host "  https://aka.ms/wmf5download" -ForegroundColor Cyan
    Write-Host ""
    Read-Host "Press Enter to exit"
    exit 1
}

# Force TLS 1.2 (required for HTTPS/Google Drive on Win7/8 where default is TLS 1.0)
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
    # Fallback: try setting directly (older .NET)
    try { [Net.ServicePointManager]::SecurityProtocol = 3072 } catch { }
}

# Check .NET 4.5+ for ZIP support
$dotNetOk = $false
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $dotNetOk = $true
} catch { }

if (-not $dotNetOk) {
    Write-Host ""
    Write-Host "  ERROR: .NET Framework 4.5 or later is required for ZIP support." -ForegroundColor Red
    Write-Host "  Windows 7 users: Download from Microsoft:" -ForegroundColor Yellow
    Write-Host "  https://www.microsoft.com/en-us/download/details.aspx?id=30653" -ForegroundColor Cyan
    Write-Host ""
    Read-Host "Press Enter to exit"
    exit 1
}

# Backward compat: accept -DriveUrl as alias
if (-not $PatchUrl -and $args -contains '-DriveUrl') {
    $idx = [array]::IndexOf($args, '-DriveUrl')
    if ($idx -ge 0 -and $idx + 1 -lt $args.Count) { $PatchUrl = $args[$idx + 1] }
}

# --- Configuration ---
$GameDir         = $PSScriptRoot
# Fallback for PS 2.0 edge case where $PSScriptRoot might be empty
if ([string]::IsNullOrEmpty($GameDir)) { $GameDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$TempDir         = Join-Path $GameDir "_update_temp"
$BackupDir       = Join-Path $GameDir "_update_backups"
$LogFile         = Join-Path $GameDir "update_log.txt"
$PatchHistory    = Join-Path $GameDir "patch_history.json"
$VerifyFile      = Join-Path $GameDir "verify.txt"
$VersionFile     = Join-Path $GameDir "client_version.txt"
$FileHashCache   = Join-Path $GameDir "file_hashes.json"

# GitHub Configuration (public repo - no token needed)
$GitHubOwner     = "aimanmail"
$GitHubRepo      = "jinonline_client"
$GitHubApiUrl    = "https://api.github.com/repos/$GitHubOwner/$GitHubRepo/releases"

# --- Client Version ---
$CurrentVersion = 1114  # default fallback
if (Test-Path $VersionFile) {
    $vRaw = (Get-Content $VersionFile -Raw).Trim()
    if ($vRaw -match '^\d+$') { $CurrentVersion = [int]$vRaw }
}
function Save-ClientVersion {
    param([int]$Version)
    $script:CurrentVersion = $Version
    $Version.ToString() | Set-Content $VersionFile -Encoding UTF8
}

# OS info for logging
$osInfo = [System.Environment]::OSVersion
$psVer  = $PSVersionTable.PSVersion

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$timestamp] [$Level] $Message"
    if (-not $Silent) {
        switch ($Level) {
            "ERROR"   { Write-Host $line -ForegroundColor Red }
            "WARN"    { Write-Host $line -ForegroundColor Yellow }
            "SUCCESS" { Write-Host $line -ForegroundColor Green }
            default   { Write-Host $line -ForegroundColor Cyan }
        }
    }
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

function Show-ProgressBar {
    param([long]$Current, [long]$Total, [string]$Label = "Downloading")
    if ($Total -le 0) { return }
    $pct = [math]::Min(100, [math]::Round(($Current / $Total) * 100))
    $barLen = 40
    $filled = [math]::Round($barLen * $pct / 100)
    $empty  = $barLen - $filled
    $bar    = ("#" * $filled) + ("-" * $empty)
    $sizeMB = [math]::Round($Current / 1MB, 1)
    $totalMB = [math]::Round($Total / 1MB, 1)
    Write-Host "`r  $Label [$bar] $pct%  ($sizeMB / $totalMB MB)   " -NoNewline
}

# --- URL Detection ---

function Get-GoogleDriveFileId {
    param([string]$InputUrl)
    if ($InputUrl -match '/d/([A-Za-z0-9_-]+)') { return $Matches[1] }
    elseif ($InputUrl -match '[?&]id=([A-Za-z0-9_-]+)') { return $Matches[1] }
    elseif ($InputUrl -match '^[A-Za-z0-9_-]{20,}$') { return $InputUrl }
    return $null
}

function Test-IsDirectUrl {
    param([string]$Url)
    return ($Url -match '^https?://' -and $Url -notmatch 'drive\.google\.com')
}

# --- Download Functions ---

function Download-WithProgress {
    param([string]$Url, [string]$OutputPath, [string]$Label = "Downloading")

    try {
        $request  = [System.Net.HttpWebRequest]::Create($Url)
        $request.Method = "GET"
        $request.AllowAutoRedirect = $true
        $request.Timeout = 30000
        $response = $request.GetResponse()
        $total    = $response.ContentLength
        $stream   = $response.GetResponseStream()
        $outStream = [System.IO.File]::Create($OutputPath)
        $buffer   = New-Object byte[] 65536
        $downloaded = 0

        do {
            $read = $stream.Read($buffer, 0, $buffer.Length)
            if ($read -gt 0) {
                $outStream.Write($buffer, 0, $read)
                $downloaded += $read
                if (-not $Silent) { Show-ProgressBar -Current $downloaded -Total $total -Label $Label }
            }
        } while ($read -gt 0)

        $outStream.Close()
        $stream.Close()
        $response.Close()
        if (-not $Silent) { Write-Host "" }  # newline after progress bar
        return $true
    }
    catch {
        Write-Log "Download error: $($_.Exception.Message)" "ERROR"
        return $false
    }
}

function Download-FromGoogleDrive {
    param([string]$FileId, [string]$OutputPath)

    $downloadUrl = "https://drive.google.com/uc?export=download&id=$FileId"
    Write-Log "Downloading from Google Drive (ID: $FileId)..."

    try {
        $response = Invoke-WebRequest -Uri $downloadUrl -SessionVariable session -UseBasicParsing -MaximumRedirection 5
        $responseText = [System.Text.Encoding]::UTF8.GetString($response.Content)

        if ($responseText -match 'confirm=([0-9A-Za-z_-]+)' -or $responseText -match 'download_warning.*?=([0-9A-Za-z_-]+)') {
            $confirmToken = $Matches[1]
            Write-Log "Large file detected, confirming download..."
            $confirmUrl = "https://drive.google.com/uc?export=download&confirm=$confirmToken&id=$FileId"
            Download-WithProgress -Url $confirmUrl -OutputPath $OutputPath -Label "Downloading patch"
        }
        elseif ($response.Headers['Content-Type'] -and $response.Headers['Content-Type'] -notlike '*text/html*') {
            [System.IO.File]::WriteAllBytes($OutputPath, $response.Content)
        }
        else {
            Write-Log "Trying alternative download method..." "WARN"
            $altUrl = "https://drive.google.com/uc?export=download&id=$FileId&confirm=t"
            Download-WithProgress -Url $altUrl -OutputPath $OutputPath -Label "Downloading patch"
        }

        if (Test-Path $OutputPath) {
            $fileSize = (Get-Item $OutputPath).Length
            if ($fileSize -lt 1000) {
                $content = Get-Content $OutputPath -Raw -ErrorAction SilentlyContinue
                if ($content -match '<html') {
                    Write-Log "Download failed - received HTML instead of file. Link may be restricted." "ERROR"
                    Remove-Item $OutputPath -Force
                    return $false
                }
            }
            $sizeMB = [math]::Round($fileSize / 1MB, 2)
            Write-Log "Downloaded: $sizeMB MB" "SUCCESS"
            return $true
        }
    }
    catch {
        Write-Log "Download failed: $($_.Exception.Message)" "ERROR"
        return $false
    }
    return $false
}

function Download-FromUrl {
    param([string]$Url, [string]$OutputPath)

    Write-Log "Downloading from: $Url"
    $success = Download-WithProgress -Url $Url -OutputPath $OutputPath -Label "Downloading patch"

    if ($success -and (Test-Path $OutputPath)) {
        $sizeMB = [math]::Round((Get-Item $OutputPath).Length / 1MB, 2)
        Write-Log "Downloaded: $sizeMB MB" "SUCCESS"
        return $true
    }
    return $false
}

function Download-WithRetry {
    param([string]$Url, [string]$OutputPath, [string]$FileId, [int]$Retries = $MaxRetries)

    for ($attempt = 1; $attempt -le $Retries; $attempt++) {
        Write-Log "Download attempt $attempt of $Retries..."
        $success = $false

        if ($FileId) {
            $success = Download-FromGoogleDrive -FileId $FileId -OutputPath $OutputPath
        }
        else {
            $success = Download-FromUrl -Url $Url -OutputPath $OutputPath
        }

        if ($success) { return $true }

        if ($attempt -lt $Retries) {
            $wait = $attempt * 3
            Write-Log "Retrying in $wait seconds..." "WARN"
            Start-Sleep -Seconds $wait
        }
    }
    Write-Log "All $Retries download attempts failed." "ERROR"
    return $false
}

# --- Hash Verification ---

# Get-FileHash is PS 4.0+; provide .NET fallback for PS 3.0 (Windows 8 default)
function Get-FileSHA256 {
    param([string]$Path)
    if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) {
        return (Get-FileHash -Path $Path -Algorithm SHA256).Hash
    }
    # .NET fallback for PS 3.0
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try {
            $hashBytes = $sha.ComputeHash($stream)
            return ([BitConverter]::ToString($hashBytes) -replace '-', '')
        } finally { $stream.Close() }
    } finally { $sha.Dispose() }
}

function Test-FileHash {
    param([string]$FilePath, [string]$Expected)

    if ([string]::IsNullOrWhiteSpace($Expected)) { return $true }

    Write-Log "Verifying file integrity (SHA256)..."
    $actual = Get-FileSHA256 -Path $FilePath
    if ($actual -eq $Expected.ToUpper().Trim()) {
        Write-Log "Hash verified OK: $actual" "SUCCESS"
        return $true
    }
    else {
        Write-Log "Hash MISMATCH!  Expected: $Expected" "ERROR"
        Write-Log "                  Actual: $actual" "ERROR"
        return $false
    }
}

# --- Backup & Rollback ---

function Backup-Files {
    param([string]$ZipPath, [string]$BackupFolder)

    if ($NoBackup) { return $null }

    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $backupSubDir = Join-Path $BackupFolder "backup_$timestamp"

    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    $backedUp = 0

    foreach ($entry in $zip.Entries) {
        if ([string]::IsNullOrEmpty($entry.Name)) { continue }
        $targetPath = Join-Path $GameDir $entry.FullName
        if (Test-Path $targetPath) {
            $backupPath = Join-Path $backupSubDir $entry.FullName
            $backupParent = Split-Path $backupPath -Parent
            if (-not (Test-Path $backupParent)) {
                New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
            }
            Copy-Item $targetPath $backupPath -Force
            $backedUp++
        }
    }
    $zip.Dispose()

    if ($backedUp -gt 0) {
        Write-Log "Backed up $backedUp existing file(s) to: backup_$timestamp" "INFO"
        return $backupSubDir
    }
    return $null
}

function Restore-Backup {
    param([string]$BackupPath)

    if (-not (Test-Path $BackupPath)) {
        Write-Log "Backup folder not found: $BackupPath" "ERROR"
        return $false
    }

    Write-Log "Restoring files from: $(Split-Path $BackupPath -Leaf)..."
    $files = Get-ChildItem $BackupPath -Recurse -File
    $restored = 0

    foreach ($file in $files) {
        $relativePath = $file.FullName.Substring($BackupPath.Length).TrimStart('\', '/')
        $targetPath = Join-Path $GameDir $relativePath
        $targetDir = Split-Path $targetPath -Parent
        if (-not (Test-Path $targetDir)) {
            New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
        }
        Copy-Item $file.FullName $targetPath -Force
        $restored++
    }

    Write-Log "Restored $restored file(s)." "SUCCESS"
    return $true
}

function Invoke-Rollback {
    if (-not (Test-Path $BackupDir)) {
        Write-Log "No backups found." "ERROR"
        return
    }

    $backups = Get-ChildItem $BackupDir -Directory | Sort-Object Name -Descending
    if ($backups.Count -eq 0) {
        Write-Log "No backups available for rollback." "ERROR"
        return
    }

    Write-Host ""
    Write-Host "  Available backups:" -ForegroundColor White
    for ($i = 0; $i -lt $backups.Count; $i++) {
        $name = $backups[$i].Name
        $fileCount = (Get-ChildItem $backups[$i].FullName -Recurse -File).Count
        Write-Host "  [$($i+1)] $name  ($fileCount files)" -ForegroundColor Cyan
    }
    Write-Host ""
    $choice = Read-Host "Select backup to restore (1-$($backups.Count)), or 0 to cancel"
    $idx = [int]$choice - 1

    if ($idx -lt 0 -or $idx -ge $backups.Count) {
        Write-Log "Rollback cancelled." "INFO"
        return
    }

    $confirmed = Read-Host "Restore '$($backups[$idx].Name)'? This will overwrite current files. (y/n)"
    if ($confirmed -eq 'y') {
        Restore-Backup -BackupPath $backups[$idx].FullName
    }
    else {
        Write-Log "Rollback cancelled." "INFO"
    }
}

# --- Backup Cleanup ---

function Remove-OldBackups {
    param([int]$Keep = $KeepBackups)

    if (-not (Test-Path $BackupDir)) { return }

    $backups = Get-ChildItem $BackupDir -Directory | Sort-Object Name -Descending
    if ($backups.Count -le $Keep) {
        Write-Log "Backups: $($backups.Count) (limit: $Keep) - nothing to clean." "INFO"
        return
    }

    $toRemove = $backups | Select-Object -Skip $Keep
    foreach ($dir in $toRemove) {
        Remove-Item $dir.FullName -Recurse -Force
        Write-Log "Removed old backup: $($dir.Name)" "INFO"
    }
    Write-Log "Cleaned $($toRemove.Count) old backup(s), kept $Keep most recent." "SUCCESS"
}

# --- Extract (Smart: skip unchanged files) ---

function Get-StreamSHA256 {
    param([System.IO.Stream]$Stream)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hashBytes = $sha.ComputeHash($Stream)
        return ([BitConverter]::ToString($hashBytes) -replace '-', '')
    } finally { $sha.Dispose() }
}

function Extract-Patch {
    param([string]$ZipPath, [string]$DestPath)

    Write-Log "Extracting patch to game directory (smart mode: skip unchanged files)..."

    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        $allEntries = @($zip.Entries | Where-Object { -not [string]::IsNullOrEmpty($_.Name) })
        $totalEntries = $allEntries.Count
        $extracted = 0
        $skipped   = 0
        $errors    = 0

        foreach ($entry in $allEntries) {
            $targetPath = Join-Path $DestPath $entry.FullName
            $targetDir = Split-Path $targetPath -Parent

            if (-not (Test-Path $targetDir)) {
                New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
            }

            # Smart check: compare hash of existing file with zip entry
            $needUpdate = $true
            if (Test-Path $targetPath) {
                try {
                    # Hash the zip entry
                    $entryStream = $entry.Open()
                    $ms = New-Object System.IO.MemoryStream
                    $entryStream.CopyTo($ms)
                    $entryStream.Close()
                    $ms.Position = 0
                    $newHash = Get-StreamSHA256 -Stream $ms

                    # Hash the existing file
                    $existStream = [System.IO.File]::OpenRead($targetPath)
                    $oldHash = Get-StreamSHA256 -Stream $existStream
                    $existStream.Close()

                    if ($newHash -eq $oldHash) {
                        $needUpdate = $false
                        $skipped++
                    }

                    # If we need to update, write from memory stream
                    if ($needUpdate) {
                        $ms.Position = 0
                        $fileStream = [System.IO.File]::Create($targetPath)
                        try { $ms.CopyTo($fileStream) }
                        finally { $fileStream.Close() }
                        $extracted++
                    }
                    $ms.Dispose()
                }
                catch {
                    Write-Log "  Failed: $($entry.FullName) - $($_.Exception.Message)" "WARN"
                    $errors++
                }
            }
            else {
                # New file - extract directly
                try {
                    $entryStream = $entry.Open()
                    $fileStream = [System.IO.File]::Create($targetPath)
                    try { $entryStream.CopyTo($fileStream) }
                    finally {
                        $fileStream.Close()
                        $entryStream.Close()
                    }
                    $extracted++
                }
                catch {
                    Write-Log "  Failed: $($entry.FullName) - $($_.Exception.Message)" "WARN"
                    $errors++
                }
            }

            if (-not $Silent -and $totalEntries -gt 0) {
                $done = $extracted + $skipped + $errors
                $pct = [math]::Round(($done / $totalEntries) * 100)
                Write-Host "`r  Processing... $done / $totalEntries ($pct%)  [new: $extracted  same: $skipped]   " -NoNewline
            }
        }

        $zip.Dispose()
        if (-not $Silent) { Write-Host "" }
        Write-Log "Updated $extracted file(s), skipped $skipped unchanged, $errors error(s)" "SUCCESS"
        return @{ Success = $true; FileCount = $extracted; Skipped = $skipped; Errors = $errors }
    }
    catch {
        Write-Log "Extraction failed: $($_.Exception.Message)" "ERROR"
        return @{ Success = $false; FileCount = 0; Skipped = 0; Errors = 1 }
    }
}

function Save-PatchHistory {
    param(
        [string]$Source,
        [int]$FileCount,
        [string]$PatchName,
        [string]$Hash = ""
    )

    $history = @()
    if (Test-Path $PatchHistory) {
        $raw = Get-Content $PatchHistory -Raw
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $parsed = $raw | ConvertFrom-Json
            if ($parsed -is [array]) { $history = @($parsed) } else { $history = @($parsed) }
        }
    }

    $entry = [ordered]@{
        date      = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        source    = $Source
        patchName = $PatchName
        files     = $FileCount
        hash      = $Hash
        fromVer   = $CurrentVersion
    }

    $history += $entry
    $history | ConvertTo-Json -Depth 3 | Set-Content $PatchHistory -Encoding UTF8
}

function Show-PatchHistory {
    if (-not (Test-Path $PatchHistory)) {
        Write-Log "No patch history found." "INFO"
        return
    }
    $items = Get-Content $PatchHistory -Raw | ConvertFrom-Json
    if (-not $items) {
        Write-Log "Patch history is empty." "INFO"
        return
    }

    Write-Host ""
    Write-Host "  ===== Patch History =====" -ForegroundColor White
    Write-Host ""
    $i = 1
    foreach ($p in $items) {
        Write-Host "  #$i  $($p.patchName)" -ForegroundColor Yellow -NoNewline
        Write-Host "  ($($p.date))" -ForegroundColor Gray
        Write-Host "      Source: $($p.source)" -ForegroundColor Cyan
        $verStr = if ($p.fromVer) { "v$($p.fromVer)" } else { 'N/A' }
        Write-Host "      Files:  $($p.files)   From: $verStr   Hash: $(if($p.hash){"$($p.hash.Substring(0,16))..."} else {'N/A'})" -ForegroundColor Cyan
        $i++
    }
    Write-Host ""
}

function Check-GitHubReleases {
    Write-Log "Checking GitHub for new releases..."
    Write-Log "Repo: $GitHubOwner/$GitHubRepo"

    try {
        # GitHub API - get all releases
        $headers = @{ 'User-Agent' = 'JinOnline-Updater/3.0' }
        $response = Invoke-WebRequest -Uri $GitHubApiUrl -UseBasicParsing -TimeoutSec 15 -Headers $headers
        $releases = $response.Content | ConvertFrom-Json

        if (-not $releases -or $releases.Count -eq 0) {
            Write-Log "No releases found on GitHub." "INFO"
            return
        }

        # Filter releases with numeric version tags (e.g., v1115, 1115)
        $newReleases = @()
        foreach ($rel in $releases) {
            $tag = $rel.tag_name -replace '^v', ''
            if ($tag -match '^\d+$') {
                $relVer = [int]$tag
                if ($relVer -gt $CurrentVersion) {
                    $newReleases += @{
                        Version     = $relVer
                        Tag         = $rel.tag_name
                        Name        = $rel.name
                        Body        = $rel.body
                        Date        = $rel.published_at
                        Assets      = $rel.assets
                    }
                }
            }
        }

        # Sort ascending so patches apply in order 1115 -> 1116
        $newReleases = @($newReleases | Sort-Object { $_.Version })

        if ($newReleases.Count -eq 0) {
            Write-Log "Client is up to date! (v$CurrentVersion)" "SUCCESS"
            return
        }

        Write-Log "Found $($newReleases.Count) new release(s)! (current: v$CurrentVersion)" "INFO"

        foreach ($rel in $newReleases) {
            Write-Log "--- Release: $($rel.Tag) - $($rel.Name) ---" "INFO"
            if ($rel.Body) {
                Write-Log "  Notes: $($rel.Body.Substring(0, [math]::Min(200, $rel.Body.Length)))" "INFO"
            }

            # Find ZIP asset in the release
            $zipAsset = $null
            foreach ($asset in $rel.Assets) {
                if ($asset.name -match '\.(zip)$') {
                    $zipAsset = $asset
                    break
                }
            }

            if (-not $zipAsset) {
                Write-Log "No ZIP file found in release $($rel.Tag). Skipping." "WARN"
                continue
            }

            Write-Log "Downloading: $($zipAsset.name) ($([math]::Round($zipAsset.size / 1MB, 1)) MB)"
            $zipPath = Join-Path $TempDir "$($rel.Tag).zip"

            # Download from GitHub release asset (browser_download_url)
            $dlOk = Download-WithRetry -Url $zipAsset.browser_download_url -OutputPath $zipPath -FileId $null
            if (-not $dlOk) {
                Write-Log "Failed to download release $($rel.Tag). Skipping." "ERROR"
                continue
            }

            # Backup existing files
            Backup-Files -ZipPath $zipPath -BackupFolder $BackupDir

            # Smart extract (skip unchanged files)
            $result = Extract-Patch -ZipPath $zipPath -DestPath $GameDir

            if ($result.Success) {
                $dlHash = Get-FileSHA256 -Path $zipPath
                Save-PatchHistory -Source "github:$GitHubOwner/$GitHubRepo@$($rel.Tag)" -FileCount $result.FileCount -PatchName $rel.Tag -Hash $dlHash
                Save-ClientVersion -Version $rel.Version
                Write-Log "Release $($rel.Tag) applied! (updated: $($result.FileCount), unchanged: $($result.Skipped))" "SUCCESS"
            }
        }

        Write-Log "All updates complete. Client version: v$CurrentVersion" "SUCCESS"
        Remove-OldBackups
    }
    catch {
        Write-Log "Could not reach GitHub: $($_.Exception.Message)" "WARN"
        Write-Log "Check your internet connection, or update manually:" "INFO"
        Write-Log "  .\UpdateClient.ps1 -PatchUrl <url>" "INFO"
    }
}

# =====================
#  MAIN ENTRY POINT
# =====================

Write-Host ""
Write-Host "================================================" -ForegroundColor White
Write-Host "  JinOnline Client Updater  v3.0" -ForegroundColor Yellow
Write-Host "  Client Version: v$CurrentVersion" -ForegroundColor White
Write-Host "  Source: github.com/$GitHubOwner/$GitHubRepo" -ForegroundColor Gray
Write-Host "  OS: $($osInfo.VersionString)  PS: $psVer" -ForegroundColor DarkGray
Write-Host "================================================" -ForegroundColor White
Write-Host ""

# Ensure working directories exist
if (-not (Test-Path $TempDir))   { New-Item -ItemType Directory -Path $TempDir   -Force | Out-Null }
if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }

# --- Mode: Show History ---
if ($ShowHistory) {
    Show-PatchHistory
    exit 0
}

# --- Mode: Rollback ---
if ($Rollback) {
    Invoke-Rollback
    Write-Host ""
    if (-not $Silent) { Read-Host "Press Enter to exit" }
    exit 0
}

# --- Mode: Clean Backups ---
if ($CleanBackups) {
    Remove-OldBackups
    Write-Host ""
    if (-not $Silent) { Read-Host "Press Enter to exit" }
    exit 0
}

# --- Mode: Auto-check GitHub ---
if ($AutoCheck) {
    Check-GitHubReleases
    if (Test-Path $TempDir) { Remove-Item $TempDir -Recurse -Force }
    Write-Host ""
    if (-not $Silent) { Read-Host "Press Enter to exit" }
    exit 0
}

# --- Mode: Interactive menu (no parameters) ---
if (-not $PatchUrl) {
    Write-Host "  [1] Paste a patch URL (Google Drive or direct link)" -ForegroundColor White
    Write-Host "  [2] Check GitHub for new updates" -ForegroundColor White
    Write-Host "  [3] Rollback to a previous backup" -ForegroundColor White
    Write-Host "  [4] View patch history" -ForegroundColor White
    Write-Host "  [5] Clean old backups (keep $KeepBackups)" -ForegroundColor White
    Write-Host "  [6] Exit" -ForegroundColor White
    Write-Host ""
    $menuChoice = Read-Host "Choose (1-6)"

    switch ($menuChoice) {
        '1' {
            Write-Host ""
            Write-Host "  Paste the patch URL from your GM:" -ForegroundColor White
            Write-Host "  (Google Drive: https://drive.google.com/file/d/xxxx/view)" -ForegroundColor Gray
            Write-Host "  (Direct:       https://example.com/patch.zip)" -ForegroundColor Gray
            Write-Host ""
            $PatchUrl = Read-Host "URL"
        }
        '2' {
            Check-GitHubReleases
            if (Test-Path $TempDir) { Remove-Item $TempDir -Recurse -Force }
            Write-Host ""
            if (-not $Silent) { Read-Host "Press Enter to exit" }
            exit 0
        }
        '3' {
            Invoke-Rollback
            Write-Host ""
            if (-not $Silent) { Read-Host "Press Enter to exit" }
            exit 0
        }
        '4' {
            Show-PatchHistory
            if (-not $Silent) { Read-Host "Press Enter to exit" }
            exit 0
        }
        '5' {
            Remove-OldBackups
            Write-Host ""
            if (-not $Silent) { Read-Host "Press Enter to exit" }
            exit 0
        }
        default {
            exit 0
        }
    }
}

# --- Validate URL ---
if ([string]::IsNullOrWhiteSpace($PatchUrl)) {
    Write-Log "No URL provided. Exiting." "ERROR"
    exit 1
}

$fileId = $null
$directUrl = $null

if (Test-IsDirectUrl $PatchUrl) {
    $directUrl = $PatchUrl
    Write-Log "Direct URL detected: $PatchUrl"
}
else {
    $fileId = Get-GoogleDriveFileId $PatchUrl
    if (-not $fileId) {
        Write-Log "Could not parse URL: $PatchUrl" "ERROR"
        Write-Log "Supported formats:" "INFO"
        Write-Log "  Google Drive: https://drive.google.com/file/d/XXXXX/view" "INFO"
        Write-Log "  Direct link:  https://example.com/patch.zip" "INFO"
        exit 1
    }
    Write-Log "Google Drive File ID: $fileId"
}

# Ask for patch name (for tracking)
$patchName = Read-Host "Patch name (e.g., 'v1.5 update', press Enter to skip)"
if ([string]::IsNullOrWhiteSpace($patchName)) {
    $patchName = "manual_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
}

# Optional hash verification
if (-not $ExpectedHash) {
    $hashInput = Read-Host "SHA256 hash to verify (press Enter to skip)"
    if (-not [string]::IsNullOrWhiteSpace($hashInput)) { $ExpectedHash = $hashInput }
}

$zipPath = Join-Path $TempDir "patch_download.zip"

# Download with retry
$success = Download-WithRetry -Url $directUrl -OutputPath $zipPath -FileId $fileId
if (-not $success) {
    Write-Log "Download failed after $MaxRetries attempts. Check the link and try again." "ERROR"
    if (-not $Silent) { Read-Host "Press Enter to exit" }
    exit 1
}

# Hash verification
if ($ExpectedHash) {
    if (-not (Test-FileHash -FilePath $zipPath -Expected $ExpectedHash)) {
        Write-Log "File integrity check failed! The download may be corrupted." "ERROR"
        Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
        if (-not $Silent) { Read-Host "Press Enter to exit" }
        exit 1
    }
}

# Verify it's a valid ZIP
try {
    $testZip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    $entryCount = $testZip.Entries.Count
    $testZip.Dispose()
    Write-Log "Zip contains $entryCount file(s)"
}
catch {
    Write-Log "Downloaded file is not a valid ZIP archive." "ERROR"
    if (-not $Silent) { Read-Host "Press Enter to exit" }
    exit 1
}

# Backup existing files
Backup-Files -ZipPath $zipPath -BackupFolder $BackupDir

# Extract
$result = Extract-Patch -ZipPath $zipPath -DestPath $GameDir
if ($result.Success) {
    $dlHash = Get-FileSHA256 -Path $zipPath
    Save-PatchHistory -Source $PatchUrl -FileCount $result.FileCount -PatchName $patchName -Hash $dlHash
    Write-Log "Patch '$patchName' applied successfully! ($($result.FileCount) files)" "SUCCESS"

    # Ask for target version number
    $verInput = Read-Host "Target version number (e.g. 1116, press Enter to skip)"
    if ($verInput -match '^\d+$') {
        Save-ClientVersion -Version ([int]$verInput)
        Write-Log "Client version updated to v$verInput" "SUCCESS"
    }

    # Update verify.txt with latest hash
    $dlHash | Set-Content $VerifyFile -Encoding UTF8
}
else {
    Write-Log "Patch failed to apply." "ERROR"
}

# Cleanup temp
if (Test-Path $TempDir) {
    Remove-Item $TempDir -Recurse -Force
    Write-Log "Cleaned up temp files."
}

# Prune old backups
Remove-OldBackups

Write-Host ""
if (-not $Silent) { Read-Host "Press Enter to exit" }
