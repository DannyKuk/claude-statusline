# Installs claude-statusline (the status line script and the slconfig skill), or
# updates it to the latest GitHub release and prints the patch notes since the
# installed one.
#
#   irm <raw url of this file> | iex    install, or replace an old install
#   update.ps1          update
#   update.ps1 -Check   only show what's new
#   update.ps1 -Force   update even if installed files were edited
#
# Exit codes: 0 done or already up to date, 1 failed (nothing changed unless it
# says so), 3 installed files were edited, so nothing was changed.
# STATUSLINE_SCRIPT=<path> if the script lives elsewhere.
param([switch]$Check, [switch]$Force)

$__run = @{ code = 0; tmp = '' }
# Empty when piped into iex. There, "exit" would close the user's window, and
# the script block below keeps functions and preferences out of their session.
$__self = if ($PSCommandPath -and (Split-Path -Leaf $PSCommandPath) -eq 'update.ps1') { $PSCommandPath } else { '' }

try {
  & {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    if ($__self) { try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch {} }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $api = if ($env:STATUSLINE_API) { $env:STATUSLINE_API } else { 'https://api.github.com/repos/DannyKuk/claude-statusline' }
    $raw = if ($env:STATUSLINE_RAW) { $env:STATUSLINE_RAW } else { 'https://raw.githubusercontent.com/DannyKuk/claude-statusline' }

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
    $skill = if ($__self) { Split-Path -Parent $__self } else { Join-Path $claude 'skills\slconfig' }
    $fresh = -not (Test-Path -LiteralPath $target)
    # Installing replaces whatever is there; the previous files are backed up.
    $replace = $Force -or -not $__self

    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('claude-statusline-' + [guid]::NewGuid())
    New-Item -ItemType Directory $tmp | Out-Null
    $__run.tmp = $tmp

    $current = if ($fresh) { '' } else { Get-ScriptVersion $target }
    $known = if ($current) { [version]$current } else { [version]'0.0.0' }

    if (-not (Save-Url "$api/releases?per_page=100" "$tmp\releases.json")) { throw 'cannot reach GitHub' }
    try {
      $list = [IO.File]::ReadAllText("$tmp\releases.json") | ConvertFrom-Json
      $releases = @($list | Where-Object { -not $_.draft -and -not $_.prerelease -and $_.tag_name -match '^v\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.tag_name.Substring(1) } -Descending)
    } catch { throw 'cannot read the release list' }
    if ($releases.Count -eq 0) { throw 'no releases found' }
    $latest = $releases[0].tag_name.Substring(1)
    $new = @($releases | Where-Object { [version]$_.tag_name.Substring(1) -gt $known })

    if ($new.Count -eq 0 -and -not $replace) {
      Write-Output "claude-statusline $current is up to date."
      return
    }
    if ($fresh) {
      Write-Output "claude-statusline $latest (not installed yet)"
    } else {
      $shown = if ($current) { $current } else { '(unknown version)' }
      Write-Output "claude-statusline $shown -> $latest"
      foreach ($r in $new) { Write-Output ''; Write-Output "## $($r.tag_name.Substring(1))"; Write-Output ([string]$r.body).Replace("`r", '') }
      Write-Output ''
    }
    if ($Check) { return }

    $files = @(
      @{ dest = $target;                          src = 'statusline.ps1' },
      @{ dest = (Join-Path $skill 'SKILL.md');   src = 'skills/slconfig/SKILL.md' },
      @{ dest = (Join-Path $skill 'update.ps1'); src = 'skills/slconfig/update.ps1' },
      @{ dest = (Join-Path $skill 'update.sh');  src = 'skills/slconfig/update.sh' }
    )

    # Download everything before touching anything.
    for ($i = 0; $i -lt $files.Count; $i++) {
      $p = "$tmp\new$i"
      if (-not (Save-Url "$raw/v$latest/$($files[$i].src)" $p) -or (Get-Item $p).Length -eq 0) { throw "cannot download $($files[$i].src)" }
    }
    if ((Get-ScriptVersion "$tmp\new0") -ne $latest) { throw "the downloaded script is not version $latest" }

    # A file that differs from its own release was edited by hand. One that can't
    # be compared counts as edited too.
    if (-not $replace -and -not $fresh) {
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
        $__run.code = 3
        return
      }
    }

    $old = @($files | Where-Object { Test-Path -LiteralPath $_.dest })
    $kept = ''
    if ($old.Count -gt 0) {
      $name = if ($current) { $current } else { 'unknown' }
      $backup = Join-Path $claude ("backups\claude-statusline-$name-" + (Get-Date -Format 'yyyyMMddHHmmss'))
      try {
        New-Item -ItemType Directory -Force $backup | Out-Null
        foreach ($f in $old) { Copy-Item -LiteralPath $f.dest $backup }
      } catch { throw "cannot back up to ${backup}: $_" }
      $kept = " Previous files: $backup"
    }
    try {
      # Copy next to the target, then rename, so no refresh sees half a script.
      for ($i = 0; $i -lt $files.Count; $i++) {
        $d = $files[$i].dest
        New-Item -ItemType Directory -Force (Split-Path -Parent $d) | Out-Null
        Copy-Item "$tmp\new$i" "$d.new" -Force
        Move-Item -LiteralPath "$d.new" -Destination $d -Force
      }
    } catch { throw "cannot replace ${d}: $_$kept" }
    $verb = if ($fresh) { 'Installed' } else { 'Updated to' }
    Write-Output "$verb $latest.$kept"

    $settings = Join-Path $claude 'settings.json'
    $leaf = [regex]::Escape((Split-Path -Leaf $target))
    if (-not (Test-Path -LiteralPath $settings) -or [IO.File]::ReadAllText($settings) -notmatch $leaf) {
      $json = $target.Replace('\', '\\')
      Write-Output ''
      Write-Output "To turn it on, add this to ${settings}:"
      Write-Output ''
      Write-Output '"statusLine": {'
      Write-Output '  "type": "command",'
      Write-Output "  `"command`": `"powershell.exe -NoProfile -ExecutionPolicy Bypass -File \`"$json\`"`","
      Write-Output '  "refreshInterval": 60'
      Write-Output '}'
    }
  }
} catch {
  [Console]::Error.WriteLine("Update failed: $_")
  $__run.code = 1
} finally {
  if ($__run.tmp) { Remove-Item -Recurse -Force $__run.tmp -ErrorAction SilentlyContinue }
}
if ($__self) { exit $__run.code }
