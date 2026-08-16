<#
    Compresses a video for upload as a GitHub Release asset (2 GB per-file limit).

    Uses Intel Quick Sync (h264_qsv) hardware encoding when available - roughly
    10x faster than software x264 on a low-power laptop CPU. Falls back to
    libx264 automatically.

    The target video bitrate is computed from the clip duration so the output
    lands under the size cap on the first try instead of after a long re-run.

    NOTE: messages are intentionally ASCII-only. Windows PowerShell 5.1 reads .ps1
    files as ANSI when there is no BOM, which mangles non-ASCII text and can break
    parsing. Persian instructions live in README.md instead.

    Usage:
        .\compress.ps1 -Source "D:\video.mp4"
        .\compress.ps1 -Source "D:\video.mp4" -MaxHeight 720 -TargetGB 1.0
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $Source,

    [string] $Destination = "output.mp4",

    # Aim below the 2 GB cap so normal bitrate variation cannot push us over.
    [ValidateRange(0.2, 1.9)]
    [double] $TargetGB = 1.6,

    [ValidateSet(480, 720, 1080, 1440, 2160)]
    [int] $MaxHeight = 1080,

    # Skip hardware encoding even if it is available.
    [switch] $ForceSoftware
)

# Deliberately NOT 'Stop': Windows PowerShell 5.1 turns anything a native command
# writes to stderr into an ErrorRecord, and ffmpeg writes all of its progress there.
# Failures are detected explicitly via $LASTEXITCODE instead.
$ErrorActionPreference = 'Continue'
$AUDIO_KBPS = 128

# winget installs ffmpeg without refreshing the PATH of already-open terminals.
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    Write-Host "ffmpeg is not installed." -ForegroundColor Red
    Write-Host "Install it:  winget install Gyan.FFmpeg"
    Write-Host "Then close this terminal and open a new one."
    exit 1
}

if (-not (Test-Path -LiteralPath $Source)) {
    Write-Host "File not found: $Source" -ForegroundColor Red
    exit 1
}

$src   = Get-Item -LiteralPath $Source
$srcGB = [math]::Round($src.Length / 1GB, 2)

# ---- probe the source ----------------------------------------------
$duration = 0.0
try {
    # Routed through cmd so the stderr redirect happens outside PowerShell.
    $probe = & cmd /c "ffprobe -v error -show_entries format=duration -of csv=p=0 `"$($src.FullName)`" 2>nul"
    $duration = [double]::Parse(($probe | Select-Object -First 1).Trim(), [Globalization.CultureInfo]::InvariantCulture)
} catch { }

if ($duration -le 0) {
    Write-Host "Could not read the duration of this file. Is it a valid video?" -ForegroundColor Red
    exit 1
}

# ---- work out the bitrate that hits the target size ----------------
$targetBits  = $TargetGB * 1GB * 8
$totalKbps   = [int](($targetBits / $duration) / 1000)
$videoKbps   = $totalKbps - $AUDIO_KBPS
$maxrateKbps = [int]($videoKbps * 1.35)   # allow busy scenes to spend more
$bufsizeKbps = $maxrateKbps * 2

if ($videoKbps -lt 400) {
    Write-Host "This clip is too long for a $TargetGB GB target ($([int]$videoKbps) kbps would look bad)." -ForegroundColor Red
    Write-Host "Use -MaxHeight 720 and/or split the video into parts." -ForegroundColor Yellow
    exit 1
}

# ---- pick an encoder ------------------------------------------------
$useQsv = $false
if (-not $ForceSoftware) {
    $encoders = & cmd /c "ffmpeg -hide_banner -encoders 2>nul"
    if ($encoders -match 'h264_qsv') {
        # Presence in the list does not prove the driver works - encode a test clip to be sure.
        $probeOut = Join-Path ([IO.Path]::GetTempPath()) "qsv_probe_$PID.mp4"
        & cmd /c "ffmpeg -hide_banner -y -f lavfi -i testsrc=size=1280x720:duration=1 -c:v h264_qsv -global_quality 26 `"$probeOut`" >nul 2>&1"
        if ($LASTEXITCODE -eq 0 -and (Test-Path $probeOut) -and (Get-Item $probeOut).Length -gt 0) {
            $useQsv = $true
        }
        Remove-Item $probeOut -ErrorAction SilentlyContinue
    }
}

$mins = [int]($duration / 60)
Write-Host ""
Write-Host "Input   : $($src.Name)  ($srcGB GB, $mins min)" -ForegroundColor Cyan
Write-Host "Output  : $Destination  (max ${MaxHeight}p, target $TargetGB GB)" -ForegroundColor Cyan
Write-Host "Encoder : $(if ($useQsv) { 'h264_qsv (Intel Quick Sync - hardware)' } else { 'libx264 (software - slower)' })" -ForegroundColor Cyan
Write-Host "Bitrate : $videoKbps kbps video + $AUDIO_KBPS kbps audio" -ForegroundColor Cyan
Write-Host ""
Write-Host "Keep the laptop plugged in. Do not close this window." -ForegroundColor Yellow
Write-Host ""

# Keep aspect ratio; trunc forces even dimensions, which H.264 requires.
$maxWidth = [int]($MaxHeight * 16 / 9)
$vf = "scale='min($maxWidth,iw)':'min($MaxHeight,ih)':force_original_aspect_ratio=decrease,scale=trunc(iw/2)*2:trunc(ih/2)*2"

$videoArgs = if ($useQsv) {
    @('-c:v', 'h264_qsv', '-b:v', "${videoKbps}k", '-maxrate', "${maxrateKbps}k", '-bufsize', "${bufsizeKbps}k")
} else {
    @('-c:v', 'libx264', '-preset', 'medium', '-pix_fmt', 'yuv420p',
      '-b:v', "${videoKbps}k", '-maxrate', "${maxrateKbps}k", '-bufsize', "${bufsizeKbps}k")
}

$started = Get-Date

# +faststart is critical: it moves the index to the front of the file so a browser
# can start playing without downloading the whole thing first.
& ffmpeg -hide_banner -y -i $src.FullName -vf $vf @videoArgs `
    -c:a aac -b:a "${AUDIO_KBPS}k" -ac 2 -movflags +faststart $Destination

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "ffmpeg failed (exit code $LASTEXITCODE). See the output above." -ForegroundColor Red
    if ($useQsv) { Write-Host "Try again with -ForceSoftware if this looks like a driver problem." -ForegroundColor Yellow }
    exit 1
}

# ---- result ---------------------------------------------------------
$out     = Get-Item -LiteralPath $Destination
$outGB   = [math]::Round($out.Length / 1GB, 2)
$elapsed = (Get-Date) - $started

Write-Host ""
Write-Host "Done in $([int]$elapsed.TotalMinutes) min." -ForegroundColor Green
Write-Host "Output size: $outGB GB  (from $srcGB GB)" -ForegroundColor Green
Write-Host ""

if ($out.Length -gt (2.0 * 1GB)) {
    Write-Host "Still over the 2 GB GitHub Release limit." -ForegroundColor Red
    Write-Host "Re-run on the ORIGINAL file with a smaller target:" -ForegroundColor Yellow
    Write-Host "  .\compress.ps1 -Source `"$($src.FullName)`" -TargetGB 1.2 -MaxHeight 720"
    exit 1
}

Write-Host "Under 2 GB - ready to upload. Next step:" -ForegroundColor Green
Write-Host "  gh release create v1 `"$Destination`" --title `"Video`" --notes `"`""
