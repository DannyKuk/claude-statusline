# Updates claude-statusline (the status line script and the slconfig skill) to
# the latest GitHub release and prints the patch notes since the installed one.
#
#   update.ps1          update
#   update.ps1 -Check   only show what's new
#   update.ps1 -Force   update even if installed files were edited
#
# Exit codes: 0 updated or already up to date, 1 failed (nothing changed unless
# it says so), 3 installed files were edited, so nothing was changed.
# STATUSLINE_SCRIPT=<path> if the script lives elsewhere.
param([switch]$Check, [switch]$Force)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$api = if ($env:STATUSLINE_API) { $env:STATUSLINE_API } else { 'https://api.github.com/repos/DannyKuk/claude-statusline' }
$raw = if ($env:STATUSLINE_RAW) { $env:STATUSLINE_RAW } else { 'https://raw.githubusercontent.com/DannyKuk/claude-statusline' }

function Stop-Update([string]$why) {
  [Console]::Error.WriteLine("Update failed: $why")
  if ($script:tmp) { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }
  exit 1
}
function Save-Url([string]$url, [string]$path) {
  try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri $url -OutFile $path; return $true } catch { return $false }
}
function Get-Normalized([string]$path) { [IO.File]::ReadAllText($path).Replace("`r", '') }
function Get-ScriptVersion([string]$path) {
  if ([IO.File]::ReadAllText($path) -match '(?m)^# version: *(\d+\.\d+\.\d+)') { return $Matches[1] }
  return ''
}

$claude = Join-Path $env:USERPROFILE '.claude'
$target = if ($env:STATUSLINE_SCRIPT) { $env:STATUSLINE_SCRIPT } else { Join-Path $claude 'statusline.ps1' }
if (-not (Test-Path -LiteralPath $target)) { Stop-Update "no status line script at $target" }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('claude-statusline-' + [guid]::NewGuid())
New-Item -ItemType Directory $tmp | Out-Null

$current = Get-ScriptVersion $target
$known = if ($current) { [version]$current } else { [version]'0.0.0' }

if (-not (Save-Url "$api/releases?per_page=100" "$tmp\releases.json")) { Stop-Update 'cannot reach GitHub' }
try {
  $list = [IO.File]::ReadAllText("$tmp\releases.json") | ConvertFrom-Json
  $releases = @($list | Where-Object { -not $_.draft -and -not $_.prerelease -and $_.tag_name -match '^v\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.tag_name.Substring(1) } -Descending)
} catch { Stop-Update 'cannot read the release list' }
if ($releases.Count -eq 0) { Stop-Update 'no releases found' }
$latest = $releases[0].tag_name.Substring(1)
$new = @($releases | Where-Object { [version]$_.tag_name.Substring(1) -gt $known })

if ($new.Count -eq 0 -and -not $Force) {
  Write-Output "claude-statusline $current is up to date."
  Remove-Item -Recurse -Force $tmp
  exit 0
}
$shown = if ($current) { $current } else { '(unknown version)' }
Write-Output "claude-statusline $shown -> $latest"
foreach ($r in $new) { Write-Output ''; Write-Output "## $($r.tag_name.Substring(1))"; Write-Output ([string]$r.body).Replace("`r", '') }
Write-Output ''
if ($Check) { Remove-Item -Recurse -Force $tmp; exit 0 }

$files = @(
  @{ dest = $target;                                  src = 'statusline.ps1' },
  @{ dest = (Join-Path $PSScriptRoot 'SKILL.md');   src = 'skills/slconfig/SKILL.md' },
  @{ dest = (Join-Path $PSScriptRoot 'update.ps1'); src = 'skills/slconfig/update.ps1' },
  @{ dest = (Join-Path $PSScriptRoot 'update.sh');  src = 'skills/slconfig/update.sh' }
)

# Download everything before touching anything.
for ($i = 0; $i -lt $files.Count; $i++) {
  $p = "$tmp\new$i"
  if (-not (Save-Url "$raw/v$latest/$($files[$i].src)" $p) -or (Get-Item $p).Length -eq 0) { Stop-Update "cannot download $($files[$i].src)" }
}
if ((Get-ScriptVersion "$tmp\new0") -ne $latest) { Stop-Update "the downloaded script is not version $latest" }

# A file that differs from its own release was edited by hand. One that can't be
# compared counts as edited too.
if (-not $Force) {
  $edited = @()
  foreach ($f in $files) {
    if (-not (Test-Path -LiteralPath $f.dest)) { continue }
    $same = $current -and (Save-Url "$raw/v$current/$($f.src)" "$tmp\old") -and
      ((Get-Normalized "$tmp\old") -ceq (Get-Normalized $f.dest))
    if (-not $same) { $edited += $f.dest }
  }
  if ($edited.Count -gt 0) {
    Write-Output 'Not updated. These files differ from the released version:'
    $edited | ForEach-Object { Write-Output "  $_" }
    Write-Output 'Run again with -Force to replace them (a backup is kept).'
    Remove-Item -Recurse -Force $tmp
    exit 3
  }
}

$name = if ($current) { $current } else { 'unknown' }
$backup = Join-Path $claude ("backups\claude-statusline-$name-" + (Get-Date -Format 'yyyyMMddHHmmss'))
try {
  New-Item -ItemType Directory -Force $backup | Out-Null
  foreach ($f in $files) { if (Test-Path -LiteralPath $f.dest) { Copy-Item -LiteralPath $f.dest $backup } }
} catch { Stop-Update "cannot back up to ${backup}: $_" }
try {
  # Copy next to the target, then rename, so no refresh sees half a script.
  for ($i = 0; $i -lt $files.Count; $i++) {
    $d = $files[$i].dest
    Copy-Item "$tmp\new$i" "$d.new" -Force
    Move-Item -LiteralPath "$d.new" -Destination $d -Force
  }
} catch { Stop-Update "cannot replace ${d}: $_ The previous files are in $backup" }
Write-Output "Updated to $latest. Previous files: $backup"
Remove-Item -Recurse -Force $tmp
exit 0
