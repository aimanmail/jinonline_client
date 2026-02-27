#Requires -Version 3.0
<#
.SYNOPSIS
    JinOnline Toolkit - All-in-One Game Manager
.DESCRIPTION
    Combines all game management tools into one launcher:
    1. Launch Game (with server status check)
    2. Multi-Client Launcher
    3. Auto Resolution Configuration
    4. Update Client (Google Drive patcher)
    5. Config Backup/Restore Manager
    6. Screenshot Organizer
    7. Auto Cleanup Tool
    8. Server Status & Diagnostics
#>

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$ScriptDir     = $PSScriptRoot
$GameExe       = Join-Path $ScriptDir "soul.exe"
$PatcherExe    = Join-Path $ScriptDir "AutoPatch\update.exe"
$IniDir        = Join-Path $ScriptDir "ini"
$ScreenshotDir = Join-Path $ScriptDir "ScreenShot"
$BackupRoot    = Join-Path $ScriptDir "_config_backups"
$SettingsPath  = Join-Path $ScriptDir "settings.ini"
$GameSetUpPath = Join-Path $ScriptDir "ini\GameSetUp.ini"
$GuiIniPath    = Join-Path $ScriptDir "ini\GUI.ini"
$LogDir        = Join-Path $ScriptDir "LOG"
$DebugDir      = Join-Path $ScriptDir "debug"

# Game server info (from SocketConfig.ini)
$GameServerIP   = "103.175.50.65"
$GameServerPort = 9528
$PatchServerIP  = "103.175.50.65"
$PatchServerPort = 9528

# ---------------------------------------------------------------------------
# Helper Functions
# ---------------------------------------------------------------------------

function Show-Header {
    param([string]$Title)
    Clear-Host
    Write-Host ""
    Write-Host "  ============================================" -ForegroundColor DarkCyan
    Write-Host "   JinOnline Toolkit" -ForegroundColor Cyan
    Write-Host "   $Title" -ForegroundColor White
    Write-Host "  ============================================" -ForegroundColor DarkCyan
    Write-Host ""
}

function Wait-Enter {
    param([string]$Msg = "Press Enter to continue...")
    Write-Host ""
    Write-Host "  $Msg" -ForegroundColor Gray
    Read-Host | Out-Null
}

function Test-ServerOnline {
    param([string]$IP, [int]$Port, [int]$TimeoutMs = 3000)
    try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $result = $tcp.BeginConnect($IP, $Port, $null, $null)
        $waited = $result.AsyncWaitHandle.WaitOne($TimeoutMs)
        if ($waited -and $tcp.Connected) {
            $tcp.Close()
            return $true
        }
        $tcp.Close()
        return $false
    }
    catch {
        return $false
    }
}

function Get-Latency {
    param([string]$IP)
    try {
        $ping = Test-Connection -ComputerName $IP -Count 3 -ErrorAction Stop
        $avg = ($ping | Measure-Object -Property ResponseTime -Average).Average
        return [math]::Round($avg, 1)
    }
    catch {
        return -1
    }
}

# =====================================================================
# MODULE 1: SERVER STATUS CHECKER
# =====================================================================

function Show-ServerStatus {
    Show-Header "Server Status & Diagnostics"

    Write-Host "  Checking game server..." -ForegroundColor Cyan -NoNewline

    $gameOnline = Test-ServerOnline -IP $GameServerIP -Port $GameServerPort
    if ($gameOnline) {
        Write-Host " ONLINE" -ForegroundColor Green
    } else {
        Write-Host " OFFLINE" -ForegroundColor Red
    }

    Write-Host "  Checking patch server..." -ForegroundColor Cyan -NoNewline
    $patchOnline = Test-ServerOnline -IP $PatchServerIP -Port $PatchServerPort
    if ($patchOnline) {
        Write-Host " ONLINE" -ForegroundColor Green
    } else {
        Write-Host " OFFLINE" -ForegroundColor Red
    }

    Write-Host ""
    Write-Host "  Measuring latency to $GameServerIP..." -ForegroundColor Cyan -NoNewline
    $latency = Get-Latency -IP $GameServerIP
    if ($latency -ge 0) {
        $color = if ($latency -lt 50) { "Green" } elseif ($latency -lt 100) { "Yellow" } else { "Red" }
        Write-Host " ${latency}ms" -ForegroundColor $color
    } else {
        Write-Host " UNREACHABLE" -ForegroundColor Red
    }

    # Version info
    Write-Host ""
    $version = "Unknown"
    $versionFile = Join-Path $ScriptDir "version.dat"
    if (Test-Path $versionFile) {
        $version = (Get-Content $versionFile -Raw).Trim()
    }
    Write-Host "  Client Version: $version" -ForegroundColor White

    # Current resolution
    if (Test-Path $SettingsPath) {
        $settings = Get-Content $SettingsPath -Raw
        if ($settings -match 'ScreenWidth=(\d+)') { $w = $Matches[1] }
        if ($settings -match 'ScreenHeight=(\d+)') { $h = $Matches[1] }
        Write-Host "  Resolution:      ${w}x${h}" -ForegroundColor White
    }

    # Disk usage
    $gameSize = (Get-ChildItem $ScriptDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    $gameSizeGB = [math]::Round($gameSize / 1GB, 2)
    Write-Host "  Client Size:     ${gameSizeGB} GB" -ForegroundColor White

    Wait-Enter
}

# =====================================================================
# MODULE 2: LAUNCH GAME (with server check)
# =====================================================================

function Start-Game {
    param([switch]$SkipCheck)

    Show-Header "Launch Game"

    if (-not $SkipCheck) {
        Write-Host "  Checking server..." -ForegroundColor Cyan -NoNewline
        $online = Test-ServerOnline -IP $GameServerIP -Port $GameServerPort
        if ($online) {
            Write-Host " ONLINE" -ForegroundColor Green
            $latency = Get-Latency -IP $GameServerIP
            if ($latency -ge 0) {
                Write-Host "  Latency: ${latency}ms" -ForegroundColor Gray
            }
        } else {
            Write-Host " OFFLINE" -ForegroundColor Red
            Write-Host ""
            Write-Host "  Server appears to be offline." -ForegroundColor Yellow
            Write-Host "  Launch anyway? (Y/N) " -ForegroundColor Yellow -NoNewline
            $ans = Read-Host
            if ($ans -notmatch '^[Yy]') { return }
        }
    }

    Write-Host ""

    # Check if patcher exists - use it for proper launch flow
    if (Test-Path $PatcherExe) {
        Write-Host "  Starting AutoPatch..." -ForegroundColor Green
        Start-Process -FilePath $PatcherExe -WorkingDirectory $ScriptDir
    }
    elseif (Test-Path $GameExe) {
        Write-Host "  Starting soul.exe directly..." -ForegroundColor Green
        Start-Process -FilePath $GameExe -WorkingDirectory $ScriptDir
    }
    else {
        Write-Host "  [ERROR] Game executable not found!" -ForegroundColor Red
        Wait-Enter
        return
    }

    Write-Host "  Game launched!" -ForegroundColor Green
    Start-Sleep -Seconds 2
}

# =====================================================================
# MODULE 3: MULTI-CLIENT LAUNCHER
# =====================================================================

function Start-MultiClient {
    Show-Header "Multi-Client Launcher"

    # Check how many are already running
    $running = @(Get-Process -Name "soul" -ErrorAction SilentlyContinue)
    Write-Host "  Currently running: $($running.Count) client(s)" -ForegroundColor Cyan
    Write-Host ""

    Write-Host "  How many additional clients to launch? (1-4): " -ForegroundColor Yellow -NoNewline
    $countInput = Read-Host
    $count = 0
    if (-not [int]::TryParse($countInput, [ref]$count) -or $count -lt 1 -or $count -gt 4) {
        Write-Host "  Invalid number." -ForegroundColor Red
        Wait-Enter
        return
    }

    if (-not (Test-Path $GameExe)) {
        Write-Host "  [ERROR] soul.exe not found!" -ForegroundColor Red
        Wait-Enter
        return
    }

    # Check server first
    Write-Host ""
    Write-Host "  Checking server..." -ForegroundColor Cyan -NoNewline
    $online = Test-ServerOnline -IP $GameServerIP -Port $GameServerPort
    if ($online) {
        Write-Host " ONLINE" -ForegroundColor Green
    } else {
        Write-Host " OFFLINE" -ForegroundColor Red
        Write-Host "  Server is offline, launch anyway? (Y/N): " -ForegroundColor Yellow -NoNewline
        $ans = Read-Host
        if ($ans -notmatch '^[Yy]') { return }
    }

    Write-Host ""
    for ($i = 1; $i -le $count; $i++) {
        Write-Host "  Launching client $i of $count..." -ForegroundColor Green
        Start-Process -FilePath $GameExe -WorkingDirectory $ScriptDir

        if ($i -lt $count) {
            Write-Host "  Waiting 5 seconds before next..." -ForegroundColor Gray
            Start-Sleep -Seconds 5
        }
    }

    $total = $running.Count + $count
    Write-Host ""
    Write-Host "  Done! $count client(s) launched ($total total)" -ForegroundColor Green
    Wait-Enter
}

# =====================================================================
# MODULE 4: CONFIG BACKUP & RESTORE MANAGER
# =====================================================================

function Show-ConfigManager {
    Show-Header "Config Backup & Restore"

    # Files to backup
    $configFiles = @(
        @{Name="settings.ini";    Path=$SettingsPath}
        @{Name="GameSetUp.ini";   Path=$GameSetUpPath}
        @{Name="GUI.ini";         Path=$GuiIniPath}
    )

    # Include per-character LOG configs
    if (Test-Path $LogDir) {
        Get-ChildItem $LogDir -Recurse -Filter "Setup.ini" | ForEach-Object {
            $rel = $_.FullName.Replace("$ScriptDir\", "")
            $configFiles += @{Name=$rel; Path=$_.FullName}
        }
    }

    Write-Host "  [1] Create Backup" -ForegroundColor Cyan
    Write-Host "  [2] Restore from Backup" -ForegroundColor Cyan
    Write-Host "  [3] List Backups" -ForegroundColor Cyan
    Write-Host "  [4] Back" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  Choice: " -ForegroundColor Yellow -NoNewline
    $choice = Read-Host

    switch ($choice) {
        "1" {
            # Create backup
            Write-Host ""
            Write-Host "  Backup name (e.g., 'main_char', 'before_patch'): " -ForegroundColor Yellow -NoNewline
            $backupName = Read-Host
            if ([string]::IsNullOrWhiteSpace($backupName)) {
                $backupName = "backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
            }
            # Sanitize name
            $backupName = $backupName -replace '[^\w\-\.]', '_'

            $backupDir = Join-Path $BackupRoot $backupName
            if (Test-Path $backupDir) {
                Write-Host "  Backup '$backupName' already exists. Overwrite? (Y/N): " -ForegroundColor Yellow -NoNewline
                $ans = Read-Host
                if ($ans -notmatch '^[Yy]') { return }
            }

            New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

            $saved = 0
            foreach ($cf in $configFiles) {
                if (Test-Path $cf.Path) {
                    $destPath = Join-Path $backupDir $cf.Name
                    $destDir = Split-Path $destPath -Parent
                    if (-not (Test-Path $destDir)) {
                        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
                    }
                    Copy-Item $cf.Path $destPath -Force
                    Write-Host "    Saved: $($cf.Name)" -ForegroundColor Green
                    $saved++
                }
            }

            # Save metadata
            @{
                created  = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                files    = $saved
                version  = if (Test-Path (Join-Path $ScriptDir "version.dat")) { (Get-Content (Join-Path $ScriptDir "version.dat") -Raw).Trim() } else { "unknown" }
            } | ConvertTo-Json | Set-Content (Join-Path $backupDir "_backup_info.json") -Encoding UTF8

            Write-Host ""
            Write-Host "  Backup '$backupName' created ($saved files)" -ForegroundColor Green
            Wait-Enter
        }
        "2" {
            # Restore from backup
            if (-not (Test-Path $BackupRoot)) {
                Write-Host "  No backups found." -ForegroundColor Yellow
                Wait-Enter
                return
            }

            $backups = Get-ChildItem $BackupRoot -Directory | Sort-Object CreationTime -Descending
            if ($backups.Count -eq 0) {
                Write-Host "  No backups found." -ForegroundColor Yellow
                Wait-Enter
                return
            }

            Write-Host ""
            $i = 1
            foreach ($b in $backups) {
                $info = ""
                $infoFile = Join-Path $b.FullName "_backup_info.json"
                if (Test-Path $infoFile) {
                    $meta = Get-Content $infoFile -Raw | ConvertFrom-Json
                    $info = "  (v$($meta.version), $($meta.created))"
                }
                Write-Host "    [$i] $($b.Name)$info" -ForegroundColor Cyan
                $i++
            }
            Write-Host ""
            Write-Host "  Choose backup to restore (1-$($backups.Count)): " -ForegroundColor Yellow -NoNewline
            $sel = Read-Host
            $selNum = 0
            if (-not [int]::TryParse($sel, [ref]$selNum) -or $selNum -lt 1 -or $selNum -gt $backups.Count) {
                Write-Host "  Invalid choice." -ForegroundColor Red
                Wait-Enter
                return
            }

            $selectedBackup = $backups[$selNum - 1]

            # Make a safety backup first
            $safetyDir = Join-Path $BackupRoot "_pre_restore_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
            New-Item -ItemType Directory -Path $safetyDir -Force | Out-Null
            foreach ($cf in $configFiles) {
                if (Test-Path $cf.Path) {
                    $destPath = Join-Path $safetyDir $cf.Name
                    $destDir = Split-Path $destPath -Parent
                    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
                    Copy-Item $cf.Path $destPath -Force
                }
            }

            # Restore files
            $restored = 0
            foreach ($cf in $configFiles) {
                $srcPath = Join-Path $selectedBackup.FullName $cf.Name
                if (Test-Path $srcPath) {
                    $destDir = Split-Path $cf.Path -Parent
                    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
                    Copy-Item $srcPath $cf.Path -Force
                    Write-Host "    Restored: $($cf.Name)" -ForegroundColor Green
                    $restored++
                }
            }

            Write-Host ""
            Write-Host "  Restored $restored files from '$($selectedBackup.Name)'" -ForegroundColor Green
            Write-Host "  Safety backup saved: _pre_restore_*" -ForegroundColor Gray
            Wait-Enter
        }
        "3" {
            # List backups
            if (-not (Test-Path $BackupRoot)) {
                Write-Host "  No backups found." -ForegroundColor Yellow
                Wait-Enter
                return
            }

            $backups = Get-ChildItem $BackupRoot -Directory | Sort-Object CreationTime -Descending
            Write-Host ""
            foreach ($b in $backups) {
                $files = (Get-ChildItem $b.FullName -File -Recurse | Where-Object { $_.Name -ne "_backup_info.json" }).Count
                $size = [math]::Round(((Get-ChildItem $b.FullName -File -Recurse | Measure-Object -Property Length -Sum).Sum / 1KB), 1)
                $info = ""
                $infoFile = Join-Path $b.FullName "_backup_info.json"
                if (Test-Path $infoFile) {
                    $meta = Get-Content $infoFile -Raw | ConvertFrom-Json
                    $info = " | v$($meta.version) | $($meta.created)"
                }
                Write-Host "    $($b.Name)  ($files files, ${size}KB$info)" -ForegroundColor Cyan
            }
            Wait-Enter
        }
    }
}

# =====================================================================
# MODULE 5: SCREENSHOT ORGANIZER
# =====================================================================

function Invoke-ScreenshotOrganizer {
    Show-Header "Screenshot Organizer"

    if (-not (Test-Path $ScreenshotDir)) {
        Write-Host "  No ScreenShot folder found." -ForegroundColor Yellow
        Wait-Enter
        return
    }

    $screenshots = Get-ChildItem $ScreenshotDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '\.(bmp|jpg|jpeg|png|tga)$' }

    if ($screenshots.Count -eq 0) {
        Write-Host "  No screenshots found." -ForegroundColor Yellow
        Wait-Enter
        return
    }

    Write-Host "  Found $($screenshots.Count) screenshot(s)" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  [1] Organize by date folders (YYYY-MM-DD)" -ForegroundColor Cyan
    Write-Host "  [2] Rename with timestamps" -ForegroundColor Cyan
    Write-Host "  [3] Both (organize + rename)" -ForegroundColor Cyan
    Write-Host "  [4] Convert BMP to PNG (save space)" -ForegroundColor Cyan
    Write-Host "  [5] Back" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  Choice: " -ForegroundColor Yellow -NoNewline
    $choice = Read-Host

    $moved = 0
    $renamed = 0
    $converted = 0

    switch ($choice) {
        {$_ -in "1","3"} {
            # Organize by date
            foreach ($ss in $screenshots) {
                $dateFolder = $ss.LastWriteTime.ToString("yyyy-MM-dd")
                $destDir = Join-Path $ScreenshotDir $dateFolder
                if (-not (Test-Path $destDir)) {
                    New-Item -ItemType Directory -Path $destDir -Force | Out-Null
                }

                $newName = $ss.Name
                if ($choice -eq "3") {
                    # Also rename with timestamp
                    $ts = $ss.LastWriteTime.ToString("HHmmss")
                    $newName = "JinOnline_${dateFolder}_${ts}$($ss.Extension)"
                    $renamed++
                }

                $destPath = Join-Path $destDir $newName
                if ($destPath -ne $ss.FullName) {
                    # Handle duplicate names
                    $counter = 1
                    while (Test-Path $destPath) {
                        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($newName)
                        $ext = [System.IO.Path]::GetExtension($newName)
                        $destPath = Join-Path $destDir "${baseName}_${counter}${ext}"
                        $counter++
                    }
                    Move-Item $ss.FullName $destPath -Force
                    $moved++
                }
            }
            Write-Host ""
            Write-Host "  Organized $moved screenshots into date folders" -ForegroundColor Green
            if ($renamed -gt 0) { Write-Host "  Renamed $renamed files with timestamps" -ForegroundColor Green }
        }
        "2" {
            # Rename only
            foreach ($ss in $screenshots) {
                $ts = $ss.LastWriteTime.ToString("yyyy-MM-dd_HHmmss")
                $newName = "JinOnline_${ts}$($ss.Extension)"
                $destPath = Join-Path $ScreenshotDir $newName
                if ($destPath -ne $ss.FullName) {
                    $counter = 1
                    while (Test-Path $destPath) {
                        $destPath = Join-Path $ScreenshotDir "JinOnline_${ts}_${counter}$($ss.Extension)"
                        $counter++
                    }
                    Rename-Item $ss.FullName $destPath
                    $renamed++
                }
            }
            Write-Host ""
            Write-Host "  Renamed $renamed screenshots" -ForegroundColor Green
        }
        "4" {
            # Convert BMP to PNG
            $bmps = $screenshots | Where-Object { $_.Extension -eq ".bmp" }
            if ($bmps.Count -eq 0) {
                Write-Host "  No BMP files to convert." -ForegroundColor Yellow
                Wait-Enter
                return
            }

            Write-Host "  Converting $($bmps.Count) BMP files to PNG..." -ForegroundColor Cyan
            Add-Type -AssemblyName System.Drawing

            foreach ($bmp in $bmps) {
                try {
                    $img = [System.Drawing.Image]::FromFile($bmp.FullName)
                    $pngPath = [System.IO.Path]::ChangeExtension($bmp.FullName, ".png")
                    $img.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)
                    $img.Dispose()

                    $oldSize = $bmp.Length
                    $newSize = (Get-Item $pngPath).Length
                    $saved = [math]::Round(($oldSize - $newSize) / 1KB, 1)

                    Remove-Item $bmp.FullName -Force
                    $converted++
                    Write-Host "    $($bmp.Name) -> PNG (saved ${saved}KB)" -ForegroundColor Green
                }
                catch {
                    Write-Host "    Failed: $($bmp.Name) - $_" -ForegroundColor Red
                }
            }
            Write-Host ""
            Write-Host "  Converted $converted BMP files to PNG" -ForegroundColor Green
        }
    }

    Wait-Enter
}

# =====================================================================
# MODULE 6: AUTO CLEANUP TOOL
# =====================================================================

function Invoke-AutoCleanup {
    Show-Header "Auto Cleanup Tool"

    $totalFreed = 0

    # Scan for cleanable items
    $cleanItems = @()

    # 1. Old .bak files
    $bakFiles = Get-ChildItem $ScriptDir -Recurse -File -Filter "*.bak.*" -ErrorAction SilentlyContinue
    $bakSize = ($bakFiles | Measure-Object -Property Length -Sum).Sum
    if ($bakFiles.Count -gt 0) {
        $cleanItems += @{
            Name  = "Backup files (.bak.*)"
            Count = $bakFiles.Count
            Size  = $bakSize
            Items = $bakFiles
        }
    }

    # 2. Debug logs
    $debugLogs = Get-ChildItem $DebugDir -File -ErrorAction SilentlyContinue
    $debugSize = ($debugLogs | Measure-Object -Property Length -Sum).Sum
    if ($debugLogs.Count -gt 0) {
        $cleanItems += @{
            Name  = "Debug logs (debug/)"
            Count = $debugLogs.Count
            Size  = $debugSize
            Items = $debugLogs
        }
    }

    # 3. GUI.ini backup files
    $guiBaks = Get-ChildItem $IniDir -File -Filter "GUI.ini.bak.*" -ErrorAction SilentlyContinue
    $guiBakSize = ($guiBaks | Measure-Object -Property Length -Sum).Sum
    if ($guiBaks.Count -gt 0) {
        $cleanItems += @{
            Name  = "GUI.ini backups"
            Count = $guiBaks.Count
            Size  = $guiBakSize
            Items = $guiBaks
        }
    }

    # 4. Old settings.ini backups
    $settingsBaks = Get-ChildItem $ScriptDir -File -Filter "settings.ini.bak.*" -ErrorAction SilentlyContinue
    $settingsBakSize = ($settingsBaks | Measure-Object -Property Length -Sum).Sum
    if ($settingsBaks.Count -gt 0) {
        $cleanItems += @{
            Name  = "settings.ini backups"
            Count = $settingsBaks.Count
            Size  = $settingsBakSize
            Items = $settingsBaks
        }
    }

    # 5. Temp update folders
    $tempDirs = @("_update_temp", "_update_backups") | ForEach-Object {
        $p = Join-Path $ScriptDir $_
        if (Test-Path $p) {
            $size = (Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
            $count = (Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue).Count
            @{FullName = $p; Size = $size; Count = $count; Name = $_}
        }
    } | Where-Object { $_ -ne $null }

    # 6. PuzzleSave folder
    $puzzleDir = Join-Path $ScriptDir "PuzzleSave"
    if (Test-Path $puzzleDir) {
        $puzzleFiles = Get-ChildItem $puzzleDir -Recurse -File -ErrorAction SilentlyContinue
        $puzzleSize = ($puzzleFiles | Measure-Object -Property Length -Sum).Sum
        if ($puzzleFiles.Count -gt 0) {
            $cleanItems += @{
                Name  = "PuzzleSave cache"
                Count = $puzzleFiles.Count
                Size  = $puzzleSize
                Items = $puzzleFiles
            }
        }
    }

    # Display findings
    if ($cleanItems.Count -eq 0 -and $tempDirs.Count -eq 0) {
        Write-Host "  Client is already clean! Nothing to remove." -ForegroundColor Green
        Wait-Enter
        return
    }

    Write-Host "  Cleanable items found:" -ForegroundColor Cyan
    Write-Host ""

    $totalSize = 0
    $totalCount = 0
    $idx = 1

    foreach ($item in $cleanItems) {
        $sizeKB = [math]::Round($item.Size / 1KB, 1)
        $sizeMB = [math]::Round($item.Size / 1MB, 2)
        $display = if ($sizeMB -ge 1) { "${sizeMB} MB" } else { "${sizeKB} KB" }
        Write-Host "    [$idx] $($item.Name): $($item.Count) files ($display)" -ForegroundColor White
        $totalSize += $item.Size
        $totalCount += $item.Count
        $idx++
    }

    foreach ($td in $tempDirs) {
        $sizeKB = [math]::Round($td.Size / 1KB, 1)
        Write-Host "    [$idx] Temp folder '$($td.Name)': $($td.Count) files (${sizeKB} KB)" -ForegroundColor White
        $totalSize += $td.Size
        $totalCount += $td.Count
        $idx++
    }

    $totalMB = [math]::Round($totalSize / 1MB, 2)
    Write-Host ""
    Write-Host "  Total: $totalCount files, $totalMB MB" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "  Clean all? (Y/N): " -ForegroundColor Yellow -NoNewline
    $ans = Read-Host

    if ($ans -notmatch '^[Yy]') {
        Write-Host "  Cancelled." -ForegroundColor Gray
        Wait-Enter
        return
    }

    # Clean!
    $freed = 0
    foreach ($item in $cleanItems) {
        foreach ($file in $item.Items) {
            try {
                Remove-Item $file.FullName -Force -ErrorAction Stop
                $freed += $file.Length
            } catch {}
        }
        Write-Host "    Cleaned: $($item.Name)" -ForegroundColor Green
    }

    foreach ($td in $tempDirs) {
        try {
            Remove-Item $td.FullName -Recurse -Force -ErrorAction Stop
            $freed += $td.Size
        } catch {}
        Write-Host "    Cleaned: $($td.Name)" -ForegroundColor Green
    }

    $freedMB = [math]::Round($freed / 1MB, 2)
    Write-Host ""
    Write-Host "  Cleanup complete! Freed $freedMB MB" -ForegroundColor Green
    Wait-Enter
}

# =====================================================================
# MAIN MENU
# =====================================================================

function Show-MainMenu {
    while ($true) {
        Show-Header "Game Manager"

        # Quick server check (non-blocking)
        $serverTag = ""
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $ar = $tcp.BeginConnect($GameServerIP, $GameServerPort, $null, $null)
            $waited = $ar.AsyncWaitHandle.WaitOne(1500)
            if ($waited -and $tcp.Connected) {
                $serverTag = "[SERVER: ONLINE]"
                $serverColor = "Green"
            } else {
                $serverTag = "[SERVER: OFFLINE]"
                $serverColor = "Red"
            }
            $tcp.Close()
        } catch {
            $serverTag = "[SERVER: ???]"
            $serverColor = "Yellow"
        }

        Write-Host "  $serverTag" -ForegroundColor $serverColor
        Write-Host ""
        Write-Host "  [1]  Launch Game" -ForegroundColor Green
        Write-Host "  [2]  Multi-Client Launcher" -ForegroundColor Green
        Write-Host "  [3]  Auto Resolution Setup" -ForegroundColor Cyan
        Write-Host "  [4]  Update Client (Google Drive)" -ForegroundColor Cyan
        Write-Host "  [5]  Config Backup & Restore" -ForegroundColor White
        Write-Host "  [6]  Screenshot Organizer" -ForegroundColor White
        Write-Host "  [7]  Auto Cleanup" -ForegroundColor White
        Write-Host "  [8]  Server Status & Diagnostics" -ForegroundColor White
        Write-Host ""
        Write-Host "  [0]  Exit" -ForegroundColor Gray
        Write-Host ""
        Write-Host "  Choice: " -ForegroundColor Yellow -NoNewline
        $choice = Read-Host

        switch ($choice) {
            "1" { Start-Game }
            "2" { Start-MultiClient }
            "3" {
                # Launch existing AutoResolution script
                $arScript = Join-Path $ScriptDir "AutoResolution.ps1"
                if (Test-Path $arScript) {
                    & $arScript
                } else {
                    Write-Host "  AutoResolution.ps1 not found." -ForegroundColor Red
                    Wait-Enter
                }
            }
            "4" {
                # Launch UpdateClient script
                $ucScript = Join-Path $ScriptDir "UpdateClient.ps1"
                if (Test-Path $ucScript) {
                    & $ucScript
                } else {
                    Write-Host "  UpdateClient.ps1 not found." -ForegroundColor Red
                    Wait-Enter
                }
            }
            "5" { Show-ConfigManager }
            "6" { Invoke-ScreenshotOrganizer }
            "7" { Invoke-AutoCleanup }
            "8" { Show-ServerStatus }
            "0" { return }
            default {
                Write-Host "  Invalid choice." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

# Start
Show-MainMenu
