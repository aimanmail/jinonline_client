#Requires -Version 3.0
<#
.SYNOPSIS
    JinOnline Auto Resolution Configurator (Self-Contained)
.DESCRIPTION
    Detects screen resolution, generates correctly positioned GUI.ini,
    and applies DPI fix for sharp rendering.
    Fully portable - only needs AutoResolution.bat + AutoResolution.ps1.
    No Python, no extra reference files required.
.NOTES
    Contains embedded layout differences between 1024x768 and 1600x900
    hand-crafted references. Uses linear interpolation to compute correct
    positions for any supported resolution.
#>

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$ScriptDir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$IniDir        = Join-Path $ScriptDir "ini"
$SettingsPath  = Join-Path $ScriptDir "settings.ini"
$GuiActivePath = Join-Path $IniDir "GUI.ini"
$GuiBasePath   = Join-Path $IniDir "GUI.ini.original"

# Reference resolution anchors (the two known-good layouts)
$RefLowW = 1024; $RefLowH = 768
$RefHighW = 1600; $RefHighH = 900

# Game executables that need DPI fix
$GameExes = @("soul.exe", "Play.exe", "AutoPatch.exe")

# Supported resolutions: ID => (Width, Height)
$SupportedResolutions = @{
    1 = @(1024, 768)
    2 = @(1360, 768)
    3 = @(1600, 900)
    4 = @(1920, 1080)
}

# ---------------------------------------------------------------------------
# Embedded GUI Differences (145 lines that change between 1024x768 & 1600x900)
# L = 0-based line index, K = key (x/y/w/h), V1 = value at 1024x768,
# V2 = value at 1600x900, A = axis (x or y) for interpolation ratio
# T = "replace" means full line replacement (non-xywh diff)
# ---------------------------------------------------------------------------
$GuiDiffs = @(
    @{L=132; K="x"; V1=0; V2=287; A="x"}
    @{L=133; K="y"; V1=707; V2=839; A="y"}
    @{L=139; K="x"; V1=646; V2=1030; A="x"}
    @{L=147; K="x"; V1=10; V2=650; A="x"}
    @{L=154; K="x"; V1=310; V2=600; A="x"}
    @{L=161; K="x"; V1=914; V2=1450; A="x"}
    @{L=169; K="x"; V1=11; V2=295; A="x"}
    @{L=170; K="y"; V1=666; V2=800; A="y"}
    @{L=183; K="x"; V1=10; V2=650; A="x"}
    @{L=190; K="x"; V1=629; V2=1030; A="x"}
    @{L=261; K="x"; V1=256; V2=556; A="x"}
    @{L=270; K="w"; V1=30; V2=280; A="x"}
    @{L=271; K="h"; V1=166; V2=130; A="y"}
    @{L=338; K="x"; V1=50; V2=650; A="x"}
    @{L=530; K="x"; V1=0; V2=650; A="x"}
    @{L=537; K="x"; V1=0; V2=650; A="x"}
    @{L=569; K="x"; V1=0; V2=650; A="x"}
    @{L=623; K="x"; V1=730; V2=1230; A="x"}
    @{L=632; K="x"; V1=0; V2=900; A="x"}
    @{L=640; K="x"; V1=267; V2=630; A="x"}
    @{L=656; K="x"; V1=804; V2=1380; A="x"}
    @{L=663; K="x"; V1=128; V2=1230; A="x"}
    @{L=674; K="x"; V1=50; V2=650; A="x"}
    @{L=681; K="x"; V1=649; V2=1030; A="x"}
    @{L=694; K="x"; V1=597; V2=1030; A="x"}
    @{L=716; K="x"; V1=239; V2=550; A="x"}
    @{L=782; K="x"; V1=128; V2=650; A="x"}
    @{L=789; K="x"; V1=108; V2=650; A="x"}
    @{L=810; K="x"; V1=0; V2=630; A="x"}
    @{L=831; K="x"; V1=128; V2=700; A="x"}
    @{L=838; K="x"; V1=128; V2=650; A="x"}
    @{L=852; K="x"; V1=215; V2=500; A="x"}
    @{L=869; K="x"; V1=0; V2=600; A="x"}
    @{L=943; K="w"; V1=274; V2=320; A="x"}
    @{L=1032; K="x"; V1=394; V2=690; A="x"}
    @{L=1041; K="x"; V1=50; V2=650; A="x"}
    @{L=1048; K="x"; V1=50; V2=600; A="x"}
    @{L=1055; K="x"; V1=10; V2=550; A="x"}
    @{L=1062; K="x"; V1=10; V2=650; A="x"}
    @{L=1069; K="x"; V1=354; V2=650; A="x"}
    @{L=1104; K="x"; V1=290; V2=550; A="x"}
    @{L=1132; K="x"; V1=100; V2=600; A="x"}
    @{L=1139; K="x"; V1=296; V2=650; A="x"}
    @{L=1169; K="x"; V1=0; V2=600; A="x"}
    @{L=1190; K="x"; V1=407; V2=695; A="x"}
    @{L=3173; K="x"; V1=0; V2=260; A="x"}
    @{L=3176; K="h"; V1=22; V2=18; A="y"}
    @{L=3180; K="x"; V1=0; V2=260; A="x"}
    @{L=3181; K="y"; V1=24; V2=18; A="y"}
    @{L=3183; K="h"; V1=22; V2=18; A="y"}
    @{L=3187; K="x"; V1=0; V2=260; A="x"}
    @{L=3188; K="y"; V1=70; V2=54; A="y"}
    @{L=3190; K="h"; V1=22; V2=18; A="y"}
    @{L=3194; K="x"; V1=0; V2=260; A="x"}
    @{L=3195; K="y"; V1=94; V2=72; A="y"}
    @{L=3197; K="h"; V1=22; V2=18; A="y"}
    @{L=3201; K="x"; V1=0; V2=260; A="x"}
    @{L=3202; K="y"; V1=46; V2=36; A="y"}
    @{L=3204; K="h"; V1=22; V2=18; A="y"}
    @{L=10296; K="x"; V1=229; V2=260; A="x"}
    @{L=10297; K="y"; V1=6; V2=8; A="y"}
    @{L=10321; K="x"; V1=252; V2=283; A="x"}
    @{L=10322; K="y"; V1=6; V2=8; A="y"}
    @{L=10537; K="x"; V1=248; V2=290; A="x"}
    @{L=14974; K="x"; V1=330; V2=650; A="x"}
    @{L=15084; K="x"; V1=50; V2=650; A="x"}
    @{L=15225; K="x"; V1=340; V2=630; A="x"}
    @{L=15620; K="w"; V1=180; V2=480; A="x"}
    @{L=15621; K="h"; V1=145; V2=60; A="y"}
    @{L=15624; K="x"; V1=0; V2=280; A="x"}
    @{L=15783; T="replace"; V="link=http://mahsuri.eliteghost.com.my/topup_raw.php"}
    @{L=15805; K="x"; V1=100; V2=550; A="x"}
    @{L=15893; K="x"; V1=312; V2=650; A="x"}
    @{L=15983; K="x"; V1=0; V2=260; A="x"}
    @{L=15984; K="y"; V1=118; V2=90; A="y"}
    @{L=15986; K="h"; V1=22; V2=18; A="y"}
    @{L=16387; K="x"; V1=373; V2=650; A="x"}
    @{L=16529; K="x"; V1=379; V2=650; A="x"}
    @{L=17393; K="w"; V1=280; V2=380; A="x"}
    @{L=17394; K="h"; V1=112; V2=130; A="y"}
    @{L=17859; K="x"; V1=600; V2=890; A="x"}
    @{L=17860; K="y"; V1=664; V2=795; A="y"}
    @{L=17872; K="x"; V1=770; V2=1010; A="x"}
    @{L=17873; K="y"; V1=668; V2=795; A="y"}
    @{L=17909; K="x"; V1=296; V2=650; A="x"}
    @{L=18139; K="x"; V1=0; V2=300; A="x"}
    @{L=18617; K="x"; V1=285; V2=700; A="x"}
    @{L=19217; K="x"; V1=0; V2=260; A="x"}
    @{L=19218; K="y"; V1=140; V2=108; A="y"}
    @{L=19220; K="h"; V1=22; V2=18; A="y"}
    @{L=19223; K="x"; V1=304; V2=600; A="x"}
    @{L=19337; K="x"; V1=400; V2=600; A="x"}
    @{L=19829; K="x"; V1=0; V2=600; A="x"}
    @{L=20758; K="x"; V1=733; V2=970; A="x"}
    @{L=20759; K="y"; V1=667; V2=795; A="y"}
    @{L=20812; K="x"; V1=297; V2=600; A="x"}
    @{L=20896; K="x"; V1=650; V2=1230; A="x"}
    @{L=21172; K="x"; V1=-25; V2=400; A="x"}
    @{L=21586; K="x"; V1=20; V2=550; A="x"}
    @{L=24351; K="x"; V1=300; V2=650; A="x"}
    @{L=25245; K="x"; V1=300; V2=550; A="x"}
    @{L=25881; K="x"; V1=324; V2=650; A="x"}
    @{L=26109; K="x"; V1=324; V2=650; A="x"}
    @{L=26367; K="x"; V1=324; V2=650; A="x"}
    @{L=26907; K="x"; V1=25; V2=550; A="x"}
    @{L=26998; K="x"; V1=205; V2=400; A="x"}
    @{L=28545; K="x"; V1=20; V2=500; A="x"}
    @{L=29403; K="x"; V1=301; V2=600; A="x"}
    @{L=30414; K="x"; V1=300; V2=600; A="x"}
    @{L=31002; K="x"; V1=0; V2=300; A="x"}
    @{L=31428; K="x"; V1=314; V2=600; A="x"}
    @{L=31458; K="x"; V1=315; V2=600; A="x"}
    @{L=31752; K="x"; V1=0; V2=300; A="x"}
    @{L=31842; K="x"; V1=375; V2=650; A="x"}
    @{L=31950; K="x"; V1=290; V2=550; A="x"}
    @{L=32106; K="x"; V1=356; V2=650; A="x"}
    @{L=32256; K="x"; V1=422; V2=650; A="x"}
    @{L=32274; K="x"; V1=316; V2=600; A="x"}
    @{L=32820; K="x"; V1=378; V2=650; A="x"}
    @{L=33242; K="x"; V1=630; V2=930; A="x"}
    @{L=33290; K="x"; V1=840; V2=950; A="x"}
    @{L=33418; K="x"; V1=320; V2=650; A="x"}
    @{L=33472; K="x"; V1=320; V2=650; A="x"}
    @{L=35161; K="x"; V1=900; V2=1500; A="x"}
    @{L=36081; K="x"; V1=100; V2=350; A="x"}
    @{L=36453; K="x"; V1=320; V2=600; A="x"}
    @{L=37429; K="x"; V1=20; V2=650; A="x"}
    @{L=38486; K="x"; V1=100; V2=650; A="x"}
    @{L=38822; K="x"; V1=18; V2=600; A="x"}
    @{L=42290; K="x"; V1=10; V2=200; A="x"}
    @{L=42560; K="x"; V1=369; V2=600; A="x"}
    @{L=44914; K="x"; V1=644; V2=930; A="x"}
    @{L=44915; K="y"; V1=660; V2=795; A="y"}
    @{L=44956; K="x"; V1=45; V2=600; A="x"}
    @{L=45648; K="x"; V1=1325; V2=650; A="x"}
    @{L=45666; K="x"; V1=126; V2=110; A="x"}
    @{L=46081; K="x"; V1=7; V2=450; A="x"}
    @{L=46591; K="x"; V1=473; V2=880; A="x"}
    @{L=46921; K="x"; V1=358; V2=650; A="x"}
    @{L=46999; K="x"; V1=280; V2=600; A="x"}
    @{L=47527; K="x"; V1=560; V2=840; A="x"}
    @{L=47528; K="y"; V1=620; V2=750; A="y"}
    @{L=48656; K="x"; V1=100; V2=550; A="x"}
    @{L=50913; K="x"; V1=605; V2=505; A="x"}
    @{L=50914; K="y"; V1=50; V2=100; A="y"}
)

# ---------------------------------------------------------------------------
# Functions
# ---------------------------------------------------------------------------

function Detect-Resolution {
    <# Detect primary monitor resolution using .NET #>
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        return @($screen.Width, $screen.Height)
    } catch {}

    # Fallback: Win32 API
    try {
        Add-Type -MemberDefinition '
            [DllImport("user32.dll")]
            public static extern int GetSystemMetrics(int nIndex);
        ' -Name "NativeMethods" -Namespace "Win32" -ErrorAction Stop
        $w = [int][Win32.NativeMethods]::GetSystemMetrics(0)
        $h = [int][Win32.NativeMethods]::GetSystemMetrics(1)
        if ($w -gt 0 -and $h -gt 0) { return @($w, $h) }
    } catch {}

    # Fallback: WMI
    try {
        $vid = Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop | Select-Object -First 1
        if ($vid.CurrentHorizontalResolution -gt 0) {
            return @([int]$vid.CurrentHorizontalResolution, [int]$vid.CurrentVerticalResolution)
        }
    } catch {}

    Write-Host "[WARN] Could not detect resolution, defaulting to 1024x768" -ForegroundColor Yellow
    return @(1024, 768)
}

function Find-ClosestResolution {
    param([int]$W, [int]$H)
    $bestKey = 1
    $bestDist = [double]::MaxValue
    foreach ($key in $SupportedResolutions.Keys) {
        $sw = $SupportedResolutions[$key][0]
        $sh = $SupportedResolutions[$key][1]
        $dist = [math]::Sqrt(($W - $sw) * ($W - $sw) + ($H - $sh) * ($H - $sh))
        if ($dist -lt $bestDist) {
            $bestDist = $dist
            $bestKey = $key
        }
    }
    return $bestKey
}

function Ensure-BaseFile {
    <#
    .SYNOPSIS
        Ensures we have a pristine 1024x768 base copy of GUI.ini.
        On first run, backs up the stock GUI.ini as GUI.ini.original.
        On subsequent runs, uses the existing backup.
    #>

    # Check for existing base files in priority order
    $candidates = @(
        $GuiBasePath,                                              # GUI.ini.original
        (Join-Path $IniDir "GUI_1024x768.ini.original"),           # Legacy name
        (Join-Path $IniDir "GUI_1024x768.ini")                    # Named variant
    )

    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) {
            if ($candidate -ne $GuiBasePath -and -not (Test-Path $GuiBasePath)) {
                Copy-Item $candidate $GuiBasePath -Force
                Write-Host "[INFO] Base file found at: $(Split-Path -Leaf $candidate)" -ForegroundColor Cyan
            }
            return $true
        }
    }

    # No base file exists yet - use current GUI.ini as the 1024x768 original
    if (Test-Path $GuiActivePath) {
        Copy-Item $GuiActivePath $GuiBasePath -Force
        Write-Host "[INFO] Created base backup: GUI.ini.original (from current GUI.ini)" -ForegroundColor Cyan
        return $true
    }

    Write-Host "[ERROR] No GUI.ini found in $IniDir" -ForegroundColor Red
    return $false
}

function Generate-GuiIni {
    param(
        [int]$TargetW,
        [int]$TargetH,
        [bool]$DeployAsActive = $true
    )

    $outputName = "GUI_${TargetW}x${TargetH}.ini"
    $outputPath = Join-Path $IniDir $outputName

    # Compute interpolation ratios
    $widthDiff  = $RefHighW - $RefLowW    # 576
    $heightDiff = $RefHighH - $RefLowH    # 132
    $ratioX = if ($widthDiff  -ne 0) { ($TargetW - $RefLowW) / $widthDiff  } else { 0 }
    $ratioY = if ($heightDiff -ne 0) { ($TargetH - $RefLowH) / $heightDiff } else { 0 }

    Write-Host "[INFO] Generating GUI for ${TargetW}x${TargetH}" -ForegroundColor Cyan
    Write-Host "       Interpolation ratios: X=$([math]::Round($ratioX, 4)), Y=$([math]::Round($ratioY, 4))"

    # Read base 1024x768 file (GBK / ANSI encoding)
    $encoding = [System.Text.Encoding]::GetEncoding(936)  # GBK
    $lines = [System.IO.File]::ReadAllLines($GuiBasePath, $encoding)
    $totalLines = $lines.Count

    # Apply embedded diffs with interpolation
    $countModified = 0
    foreach ($diff in $GuiDiffs) {
        $idx = $diff.L
        if ($idx -ge $totalLines) { continue }

        if ($diff.ContainsKey("T") -and $diff.T -eq "replace") {
            # Full line replacement (e.g. URL change)
            $lines[$idx] = $diff.V
            $countModified++
        }
        elseif ($diff.ContainsKey("K")) {
            # Coordinate interpolation
            $key   = $diff.K
            $v1    = [double]$diff.V1
            $v2    = [double]$diff.V2
            $axis  = $diff.A
            $delta = $v2 - $v1

            $ratio  = if ($axis -eq "x") { $ratioX } else { $ratioY }
            $newVal = [int][math]::Round($v1 + $delta * $ratio)

            $lines[$idx] = "$key=$newVal"
            $countModified++
        }
    }

    # Backup existing file
    if (Test-Path $outputPath) {
        $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
        Copy-Item $outputPath "$outputPath.bak.$timestamp" -Force
    }

    # Write output with GBK encoding (no BOM)
    [System.IO.File]::WriteAllLines($outputPath, $lines, $encoding)
    Write-Host "[INFO] Modified $countModified lines, generated: $outputName" -ForegroundColor Green

    # Deploy as GUI.ini (the file the game actually loads)
    if ($DeployAsActive) {
        if (Test-Path $GuiActivePath) {
            $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
            Copy-Item $GuiActivePath "$GuiActivePath.bak.$timestamp" -Force
        }
        Copy-Item $outputPath $GuiActivePath -Force
        Write-Host "[INFO] Deployed as GUI.ini (active game file)" -ForegroundColor Green
    }

    return $true
}

function Update-Settings {
    param([int]$ScreenId, [int]$TargetW, [int]$TargetH)

    if (-not (Test-Path $SettingsPath)) {
        Write-Host "[WARN] settings.ini not found" -ForegroundColor Yellow
        return
    }

    $content  = Get-Content $SettingsPath -Raw
    $original = $content

    $content = $content -replace '(?m)^(DefaultScreen\s*=\s*).*$', "`${1}$ScreenId"
    $content = $content -replace '(?m)^(ScreenWidth\s*=\s*).*$',   "`${1}$TargetW"
    $content = $content -replace '(?m)^(ScreenHeight\s*=\s*).*$',  "`${1}$TargetH"

    if ($content -ne $original) {
        $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
        Copy-Item $SettingsPath "$SettingsPath.bak.$timestamp" -Force
        Set-Content $SettingsPath $content -NoNewline
        Write-Host "[INFO] Updated settings.ini: DefaultScreen=$ScreenId, ${TargetW}x${TargetH}" -ForegroundColor Green
    } else {
        Write-Host "[INFO] settings.ini already up to date."
    }
}

function Apply-DpiFix {
    <#
    .SYNOPSIS
        Applies DPI scaling override for game executables to fix blurriness.
        Sets "Application" DPI override so the game renders at native resolution.
    #>
    Write-Host ""
    Write-Host "[INFO] Applying DPI scaling fix for sharp rendering..." -ForegroundColor Cyan

    $compatFlags = "~ HIGHDPIAWARE"
    $layersKey   = "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers"

    # Ensure registry key exists
    if (-not (Test-Path $layersKey)) {
        New-Item -Path $layersKey -Force | Out-Null
    }

    foreach ($exe in $GameExes) {
        $exePath = Join-Path $ScriptDir $exe
        if (Test-Path $exePath) {
            try {
                Set-ItemProperty -Path $layersKey -Name $exePath -Value $compatFlags -Force
                Write-Host "  [OK] DPI fix applied: $exe" -ForegroundColor Green
            } catch {
                Write-Host "  [WARN] Could not set DPI fix for $exe : $_" -ForegroundColor Yellow
            }
        }
    }

    # Create application manifests for per-monitor DPI awareness
    $manifestTemplate = @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0" xmlns:asmv3="urn:schemas-microsoft-com:asm.v3">
  <asmv3:application>
    <asmv3:windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">permonitorv2,permonitor,system</dpiAwareness>
    </asmv3:windowsSettings>
  </asmv3:application>
</assembly>
'@

    foreach ($exe in $GameExes) {
        $exePath = Join-Path $ScriptDir $exe
        if (Test-Path $exePath) {
            $manifestPath = "$exePath.manifest"
            if (-not (Test-Path $manifestPath)) {
                Set-Content $manifestPath $manifestTemplate -Encoding UTF8
                Write-Host "  [OK] DPI manifest created: $exe.manifest" -ForegroundColor Green
            }
        }
    }

    Write-Host "[INFO] DPI fix complete. Game will render at native resolution." -ForegroundColor Green
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

Write-Host ""
Write-Host "============================================================" -ForegroundColor White
Write-Host "  JinOnline Auto Resolution Configurator" -ForegroundColor Cyan
Write-Host "  Portable - just copy .bat + .ps1 to any game folder" -ForegroundColor Gray
Write-Host "============================================================" -ForegroundColor White
Write-Host ""

# Ensure we have a pristine 1024x768 base file
if (-not (Ensure-BaseFile)) {
    Write-Host "[FATAL] Cannot proceed without a base GUI.ini file." -ForegroundColor Red
    Write-Host "Press any key to exit..." -ForegroundColor Gray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    exit 1
}

# Detect screen resolution
$detected  = Detect-Resolution
$detectedW = $detected[0]
$detectedH = $detected[1]
$autoId    = Find-ClosestResolution $detectedW $detectedH
Write-Host "[INFO] Detected screen resolution: ${detectedW}x${detectedH}" -ForegroundColor Cyan
Write-Host ""

# ---------------------------------------------------------------------------
# Resolution Selection Menu
# ---------------------------------------------------------------------------
Write-Host "  Select resolution:" -ForegroundColor White
Write-Host ""
foreach ($key in ($SupportedResolutions.Keys | Sort-Object)) {
    $rw = $SupportedResolutions[$key][0]
    $rh = $SupportedResolutions[$key][1]
    $tag = if ($key -eq $autoId) { " <-- detected" } else { "" }
    Write-Host "    [$key]  ${rw} x ${rh}$tag" -ForegroundColor Cyan
}
Write-Host "    [0]  Generate ALL resolutions" -ForegroundColor Gray
Write-Host ""
Write-Host -NoNewline "  Enter choice (1-4, or 0 for all) [default=$autoId]: " -ForegroundColor Yellow
$userInput = Read-Host

# Parse user choice
if ([string]::IsNullOrWhiteSpace($userInput)) {
    $choice = $autoId
} else {
    $choice = 0
    if ([int]::TryParse($userInput.Trim(), [ref]$choice)) {
        # valid
    } else {
        $choice = $autoId
    }
}

if ($choice -eq 0) {
    $runAll = $true
    $screenId = $autoId
    $targetW  = $SupportedResolutions[$autoId][0]
    $targetH  = $SupportedResolutions[$autoId][1]
} elseif ($SupportedResolutions.ContainsKey($choice)) {
    $runAll   = $false
    $screenId = $choice
    $targetW  = $SupportedResolutions[$choice][0]
    $targetH  = $SupportedResolutions[$choice][1]
} else {
    Write-Host "[WARN] Invalid choice '$userInput', using detected resolution." -ForegroundColor Yellow
    $runAll   = $false
    $screenId = $autoId
    $targetW  = $SupportedResolutions[$autoId][0]
    $targetH  = $SupportedResolutions[$autoId][1]
}

Write-Host ""
Write-Host "[INFO] Selected: ${targetW}x${targetH} (DefaultScreen=$screenId)" -ForegroundColor Green
Write-Host ""

# Generate GUI files
if ($runAll) {
    Write-Host "[INFO] Generating GUI files for ALL resolutions..." -ForegroundColor Cyan
    Write-Host ""
    foreach ($key in ($SupportedResolutions.Keys | Sort-Object)) {
        $tw = $SupportedResolutions[$key][0]
        $th = $SupportedResolutions[$key][1]
        Write-Host "--- Resolution $key`: ${tw}x${th} ---" -ForegroundColor White
        Generate-GuiIni -TargetW $tw -TargetH $th -DeployAsActive $false | Out-Null
        Write-Host ""
    }
    # Deploy the selected resolution as GUI.ini
    $activePath = Join-Path $IniDir "GUI_${targetW}x${targetH}.ini"
    if (Test-Path $activePath) {
        if (Test-Path $GuiActivePath) {
            $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
            Copy-Item $GuiActivePath "$GuiActivePath.bak.$timestamp" -Force
        }
        Copy-Item $activePath $GuiActivePath -Force
        Write-Host "[INFO] Deployed GUI_${targetW}x${targetH}.ini as GUI.ini" -ForegroundColor Green
    }
} else {
    Generate-GuiIni -TargetW $targetW -TargetH $targetH -DeployAsActive $true | Out-Null
}

Write-Host ""

# Update settings.ini
Update-Settings -ScreenId $screenId -TargetW $targetW -TargetH $targetH

# Apply DPI fix for sharpness
Apply-DpiFix

Write-Host ""
Write-Host "============================================================" -ForegroundColor White
Write-Host "  Configuration complete! Resolution: ${targetW}x${targetH}" -ForegroundColor Green
Write-Host "  GUI.ini deployed. DPI fix applied." -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor White
Write-Host ""
Write-Host "Press any key to exit..." -ForegroundColor Gray
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
