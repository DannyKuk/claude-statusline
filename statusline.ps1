# Statusline script (PowerShell)
# version: 1.2.0
$ErrorActionPreference = 'SilentlyContinue'
$__input = [Console]::In.ReadToEnd()
try { $j = $__input | ConvertFrom-Json } catch { $j = $null }

# Terminal width for flex-spacer math. STATUSLINE_COLS env var overrides;
# else WindowWidth (throws on redirected stdout / CI), else 80.
$STATUSLINE_COLS = if ($env:STATUSLINE_COLS) {
  try { [int]$env:STATUSLINE_COLS } catch { 80 }
} else {
  try { [Console]::WindowWidth } catch { 80 }
}

# Visible-character length: strip CSI SGR sequences then .Length.
# Wide glyphs (emoji, CJK) count as 1 column - same simplification as the
# interpret backend uses.
function __visibleLen([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return 0 }
  $stripped = $s -replace "$([char]27)\[[0-9;]*m", ''
  return $stripped.Length
}

function __get($obj, [string]$path) {
  if ($null -eq $obj -or [string]::IsNullOrEmpty($path)) { return '' }
  $cur = $obj
  foreach ($p in $path.Split('.')) {
    if ($null -eq $cur) { return '' }
    $prop = $cur.PSObject.Properties[$p]
    if ($null -eq $prop) { return '' }
    $cur = $prop.Value
  }
  if ($null -eq $cur) { return '' }
  return $cur
}

function __field([string]$path) { [string](__get $j $path) }
function __sgr([string]$codes) {
  if ([string]::IsNullOrEmpty($codes)) { return '' }
  return "$([char]27)[${codes}m"
}
function __reset() { return "$([char]27)[0m" }

# Output sink: when $__SINK is non-null, __emit/__write append to it
# (used for flex-spacer chunk capture). Otherwise bytes go straight to the
# raw standard-output stream as UTF-8.
#
# We deliberately bypass [Console]::Out.Write: that re-encodes through
# [Console]::OutputEncoding, which on Windows PowerShell 5.1 defaults to the
# console's OEM code page (e.g. IBM437 / CP1252). Those code pages can't
# represent the block-bar glyphs, box drawing, or emoji a statusline may emit,
# so they get mangled to '?' regardless of the terminal's own encoding. Writing
# UTF-8 bytes straight to the handle is independent of the console code page AND
# of host color handling. The compiled body below keeps all literals ASCII
# (non-ASCII is emitted as [char] escapes) so the in-memory strings are correct
# even when PowerShell 5.1 parses this BOM-less file as its OEM code page.
$__SINK = $null
$__stdout = [Console]::OpenStandardOutput()
function __write([string]$text) {
  if ($null -eq $script:__SINK) {
    $__b = [System.Text.Encoding]::UTF8.GetBytes($text)
    $script:__stdout.Write($__b, 0, $__b.Length)
  } else { $script:__SINK.Append($text) | Out-Null }
}
function __emit([string]$codes, [string]$text) {
  $out = ''
  if ($codes) { $out += __sgr $codes }
  $out += $text
  if ($codes) { $out += __reset }
  __write $out
}
function __basename([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return '' }
  $idx = [Math]::Max($s.LastIndexOf('/'), $s.LastIndexOf('\'))
  if ($idx -ge 0) { return $s.Substring($idx + 1) } else { return $s }
}
function __compact([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return '' }
  $sep = '/'
  if (($s.IndexOf('\') -ge 0) -and ($s.IndexOf('/') -lt 0)) { $sep = '\' }
  $leading = ''
  $body = $s
  if ($s.StartsWith($sep)) { $leading = $sep; $body = $s.Substring(1) }
  if ($body -eq '') { return $leading }
  $parts = $body -split [regex]::Escape($sep)
  if ($parts.Length -le 1) { return $s }
  $last = $parts[$parts.Length - 1]
  $collapsed = New-Object System.Collections.Generic.List[string]
  for ($i = 0; $i -lt $parts.Length - 1; $i++) {
    $seg = $parts[$i]
    if ([string]::IsNullOrEmpty($seg)) { $collapsed.Add('') }
    else { $collapsed.Add($seg.Substring(0, 1)) }
  }
  $collapsed.Add($last)
  return $leading + ($collapsed -join $sep)
}
function __tildify([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return '' }
  $h = $env:USERPROFILE
  if (-not $h) { $h = $env:HOME }
  if ($h -and $s.StartsWith($h)) { return '~' + $s.Substring($h.Length) }
  return $s
}
function __truncate([string]$s, [int]$n) {
  if ($n -le 0 -or $s.Length -le $n) { return $s }
  if ($n -le 1) { return $s.Substring(0, $n) }
  return $s.Substring(0, $n - 1) + [char]0x2026
}
function __costFmt([string]$v, [int]$prec) {
  $n = 0.0
  [double]::TryParse($v, [ref]$n) | Out-Null
  return '$' + $n.ToString('F' + $prec)
}
function __durHms([string]$v) {
  $ms = 0; [int64]::TryParse($v, [ref]$ms) | Out-Null
  $total = [int]([math]::Floor($ms / 1000))
  # [int] casts are load-bearing: "D2" is integer-only and throws on the double
  # that [math]::Floor returns. Only the $h branch below hit it - the other one
  # applies D2 to $s, which was already an int.
  $h = [int][math]::Floor($total / 3600)
  $m = [int][math]::Floor(($total % 3600) / 60)
  $s = [int]($total % 60)
  if ($h -gt 0) { return ('{0}:{1:D2}:{2:D2}' -f $h, $m, $s) }
  return ('{0}:{1:D2}' -f $m, $s)
}
function __durHuman([string]$v) {
  $ms = 0; [int64]::TryParse($v, [ref]$ms) | Out-Null
  $total = [int]([math]::Floor($ms / 1000))
  if ($total -lt 60) { return ('{0}s' -f $total) }
  $m = [math]::Floor($total / 60); $s = $total % 60
  if ($m -lt 60) { if ($s -gt 0) { return ('{0}m {1}s' -f $m, $s) } else { return ('{0}m' -f $m) } }
  $h = [math]::Floor($m / 60); $mm = $m % 60
  if ($mm -gt 0) { return ('{0}h {1}m' -f $h, $mm) } else { return ('{0}h' -f $h) }
}
function __bar([string]$v, [int]$width, [string]$filled, [string]$empty) {
  $p = 0.0; [double]::TryParse($v, [ref]$p) | Out-Null
  if ($p -lt 0) { $p = 0 } elseif ($p -gt 100) { $p = 100 }
  $n = [int][math]::Round(($p * $width) / 100)
  $e = $width - $n
  return ($filled * $n) + ($empty * $e)
}
function __normInt([string]$v) {
  if ([string]::IsNullOrEmpty($v)) { return 0 }
  $idx = $v.IndexOf('.')
  if ($idx -ge 0) { $v = $v.Substring(0, $idx) }
  $n = 0
  if (-not [int64]::TryParse($v, [ref]$n)) { return 0 }
  if ($n -lt 0) { return 0 }
  return $n
}
function __fmtTokenCompact([string]$v) {
  $n = __normInt $v
  if ($n -lt 1000) { return [string]$n }
  if ($n -lt 1000000) {
    $whole = [math]::Floor($n / 1000)
    $rem = $n - ($whole * 1000)
    $dec = [math]::Floor($rem / 100)
    if ($dec -eq 0) { return ('{0}k' -f $whole) }
    return ('{0}.{1}k' -f $whole, $dec)
  }
  $whole = [math]::Floor($n / 1000000)
  $rem = $n - ($whole * 1000000)
  $dec = [math]::Floor($rem / 100000)
  if ($dec -eq 0) { return ('{0}M' -f $whole) }
  return ('{0}.{1}M' -f $whole, $dec)
}
function __fmtTokenFull([string]$v) {
  $n = __normInt $v
  return $n.ToString('N0', [System.Globalization.CultureInfo]::InvariantCulture)
}
function __tokensUsed() { __field 'context_window.total_input_tokens' }
function __tokensTotal() { __field 'context_window.context_window_size' }
function __tokensRemaining() {
  $u = __normInt (__tokensUsed)
  $t = __normInt (__tokensTotal)
  $r = $t - $u
  if ($r -lt 0) { $r = 0 }
  return [string]$r
}
function __tokensPctInt() {
  $p = __field 'context_window.used_percentage'
  return [string](__normInt $p)
}
# Branch name plus its state, as a coloured segment: "*" for uncommitted
# changes (untracked files included), and up/down arrows for commits ahead of/
# behind the upstream as of the last fetch. One status call covers both;
# --no-optional-locks keeps a refresh from contending with git commands Claude
# runs at the same moment.
function __branchSeg() {
  $cwd = __field 'workspace.current_dir'
  if (-not $cwd) { $cwd = __field 'cwd' }
  $b = ''; $dirty = ''; $ahead = 0; $behind = 0
  if ($cwd -and (Get-Command git -ErrorAction SilentlyContinue)) {
    foreach ($line in @(& git --no-optional-locks -C "$cwd" status --porcelain=v2 --branch 2>$null)) {
      if ($line -like '# branch.head *') { $b = $line.Substring(14) }
      elseif ($line -match '^# branch\.ab \+(\d+) -(\d+)') { $ahead = [int]$Matches[1]; $behind = [int]$Matches[2] }
      elseif ($line -and -not $line.StartsWith('#')) { $dirty = '*' }
    }
  }
  if ($b -eq '(detached)') { $b = 'HEAD' }
  if (-not $b) { return (__seg $C_BRANCH (__field 'workspace.git_worktree')) }
  $ab = ''
  if ($ahead -gt 0) { $ab += [string][char]0x2191 + $ahead }
  if ($behind -gt 0) { $ab += [string][char]0x2193 + $behind }
  if ($ab) { $ab = ' ' + $ab }
  return (__seg $C_BRANCH $b) + (__seg $C_DIRTY $dirty) + (__seg $C_LABEL $ab)
}
function __gitDirty() {
  $cwd = __field 'workspace.current_dir'
  if (-not $cwd) { $cwd = __field 'cwd' }
  if ($cwd -and (Get-Command git -ErrorAction SilentlyContinue)) {
    $s = & git -C "$cwd" status --porcelain 2>$null
    if ($s) { return '1' }
  }
  return '0'
}
function __tick() {
  if ($env:STATUSLINE_CLOCK_OVERRIDE) {
    $o = 0
    if ([int64]::TryParse($env:STATUSLINE_CLOCK_OVERRIDE, [ref]$o)) { return $o }
  }
  return [DateTimeOffset]::Now.ToUnixTimeSeconds()
}
function __relTime([string]$v) {
  if ([string]::IsNullOrEmpty($v)) { return '' }
  $target = 0.0
  if (-not [double]::TryParse($v, [ref]$target)) { return '' }
  $now = __tick
  $diff = [int]([math]::Floor($target - $now))
  if ($diff -le 0) { return '' }
  if ($diff -lt 60) { return ('T-{0}s' -f $diff) }
  # [int] casts as in __durHms: "D2" is integer-only and throws on a double.
  if ($diff -lt 3600) {
    $m = [int][math]::Floor($diff / 60); $s = [int]($diff % 60)
    return ('T-{0}m{1:D2}s' -f $m, $s)
  }
  $h = [int][math]::Floor($diff / 3600); $rem = [int][math]::Floor(($diff % 3600) / 60)
  return ('T-{0}h{1:D2}m' -f $h, $rem)
}

# Bare compact countdown to a unix-epoch-seconds target: "2h14m", "14m", "<1m".
# __relTime does the same arithmetic but prefixes "T-", which reads as a launch
# clock; this one is used as a LABEL, so it stays bare. Returns '' when the
# target is absent, unparseable, or already past, letting the caller fall back.
#
# The floors are cast to [int] before formatting: PowerShell division promotes
# to double, [math]::Floor keeps it double, and the "D2" format specifier is
# integer-only - it throws on a double.
function __untilReset([string]$v) {
  if ([string]::IsNullOrEmpty($v)) { return '' }
  $target = 0.0
  if (-not [double]::TryParse($v, [ref]$target)) { return '' }
  $diff = [int]([math]::Floor($target - (__tick)))
  if ($diff -le 0) { return '' }
  $h = [int][math]::Floor($diff / 3600)
  $m = [int][math]::Floor(($diff % 3600) / 60)
  if ($h -gt 0) { return ('{0}h{1:D2}m' -f $h, $m) }
  if ($m -gt 0) { return ('{0}m' -f $m) }
  return '<1m'
}

# ---- palette --------------------------------------------------------------
# 256-colour codes, not truecolour: every terminal that runs Claude Code
# handles these. NO_COLOR (the de-facto standard) blanks every code, and __seg
# then emits bare text with no SGR bytes at all.
$__NOCOLOR = [bool]$env:NO_COLOR
function __c([string]$codes) { if ($__NOCOLOR) { return '' } else { return $codes } }

$C_MODEL  = __c '38;5;80'   # turquoise - the identity anchor
$C_DIR    = __c '38;5;252'  # near-white
$C_BRANCH = __c '38;5;108'  # muted git green
$C_DIRTY  = __c '38;5;215'  # soft orange - uncommitted changes
$C_SEP    = __c '38;5;240'  # dark grey, recedes
$C_LABEL  = __c '38;5;244'  # grey, quieter than the number it labels
$C_TEAM   = __c '38;5;141'  # soft purple
$C_ENERGY = __c '38;5;179'  # soft amber

# ---- settings -------------------------------------------------------------
# Segments named on a "hide = a, b" line in ~/.claude/claude-statusline.conf
# (or $env:STATUSLINE_CONFIG) are skipped, not just blanked, so hiding "energy"
# also skips the transcript parse. "ctx = compact" switches the context
# percentage to the one Claude Code reports. "#" starts a comment. No file shows
# everything.
$__config = $env:STATUSLINE_CONFIG
if (-not $__config) {
  $__h = $env:USERPROFILE
  if (-not $__h) { $__h = $env:HOME }
  $__config = Join-Path $__h '.claude/claude-statusline.conf'
}
$__hidden = @()
$__ctxMode = 'full'
try {
  foreach ($__l in [System.IO.File]::ReadAllLines($__config)) {
    if ($__l -match '^\s*hide\s*=([^#]*)') {
      $__hidden += @($Matches[1].Split(',') | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
    } elseif ($__l -match '^\s*ctx\s*=([^#]*)') {
      $__ctxMode = $Matches[1].Trim().ToLowerInvariant()
    }
  }
} catch {}
function __shown([string]$name) { return $script:__hidden -notcontains $name }

# Used-percentage ramp: turquoise while healthy, warming to red at the wall.
# Thresholds read as USED, so for both figures higher is worse.
function __pctColor([int]$p) {
  if ($p -ge 90) { return (__c '1;38;5;196') }  # bold red
  if ($p -ge 80) { return (__c '38;5;208') }    # orange
  if ($p -ge 60) { return (__c '38;5;220') }    # yellow
  return (__c '38;5;79')                        # turquoise-green
}

# A coloured segment, or '' for empty text so the joiner can drop it rather
# than leave a doubled separator behind.
function __seg([string]$codes, [string]$text) {
  if ([string]::IsNullOrEmpty($text)) { return '' }
  if ([string]::IsNullOrEmpty($codes)) { return $text }
  return (__sgr $codes) + $text + (__reset)
}

# Grey label plus threshold-coloured number, e.g. "5h 37%". __normInt truncates,
# so a float field renders as "37%" rather than "37.482352%".
function __pctSeg([string]$label, [string]$raw) {
  if ([string]::IsNullOrEmpty($raw)) { return '' }
  $n = __normInt $raw
  return (__seg $C_LABEL ($label + ' ')) + (__seg (__pctColor $n) ("$n" + '%'))
}

# Context usage with the sizes behind the percentage, e.g. "ctx 29% (114k/400k)".
# The percentage is computed from the token counts, because used_percentage can
# be relative to a smaller window than context_window_size: Claude Code 2.1.355
# reports 39 for 156k tokens of a 1M window. It's only the fallback for input
# without token counts. Whole thousands: decimals would only flicker.
function __ctxSeg {
  $raw = __field 'context_window.used_percentage'
  $used = __normInt (__tokensUsed)
  $size = __normInt (__tokensTotal)
  if ([string]::IsNullOrEmpty($raw) -or $used -le 0 -or $size -le 0) { return (__pctSeg 'ctx' $raw) }
  $u = __fmtTokenCompact ($used - $used % 1000)
  # "ctx = compact": Claude Code's own percentage. The window behind it isn't in
  # the input, so only the used tokens are shown.
  if ($script:__ctxMode -eq 'compact') { return (__pctSeg 'ctx' $raw) + (__seg $C_LABEL " ($u)") }
  $p = [math]::Min(100, [math]::Floor(($used * 100 + $size / 2) / $size))
  $pct = __pctSeg 'ctx' ([string]$p)
  $t = __fmtTokenCompact ($size - $size % 1000)
  return $pct + (__seg $C_LABEL " ($u/$t)")
}

# "(up arrow) 1.2.0" when a newer release exists; /slconfig update installs it.
# The latest release is looked up at most once a day by a detached curl, so a
# refresh never waits for the network. Its raw answer is the cache. Touching the
# file first keeps parallel sessions, or being offline, from retrying at once.
function __updateSeg {
  $cache = Join-Path ([System.IO.Path]::GetTempPath()) 'claude-statusline-latest.json'
  $api = $env:STATUSLINE_API
  if (-not $api) { $api = 'https://api.github.com/repos/DannyKuk/claude-statusline' }
  try {
    $f = New-Object System.IO.FileInfo $cache
    if (-not $f.Exists -or $f.LastWriteTimeUtc -lt [DateTime]::UtcNow.AddDays(-1)) {
      if ($f.Exists) { $f.LastWriteTimeUtc = [DateTime]::UtcNow } else { [System.IO.File]::WriteAllText($cache, '') }
      Start-Process curl.exe -WindowStyle Hidden -ErrorAction Stop -ArgumentList "-fsSL --max-time 20 -o `"$cache`" `"$api/releases/latest`""
    }
    if ([System.IO.File]::ReadAllText($cache) -notmatch '"tag_name":\s*"v(\d+\.\d+\.\d+)"') { return '' }
    $latest = $Matches[1]
    if ([System.IO.File]::ReadAllText($PSCommandPath) -notmatch '(?m)^# version: *(\d+\.\d+\.\d+)') { return '' }
    if ([version]$latest -gt [version]$Matches[1]) { return (__seg $C_DIRTY ([string][char]0x2191 + " $latest")) }
  } catch {}
  return ''
}

# Claude org (team) name from the local login. It is not in the statusline
# JSON, so read it from ~/.claude.json; '' when logged out or on an API key.
function __team() {
  $h = $env:USERPROFILE
  if (-not $h) { $h = $env:HOME }
  try {
    $cfg = Get-Content -Raw (Join-Path $h '.claude.json') | ConvertFrom-Json
    $org  = [string](__get $cfg 'oauthAccount.organizationName')
    $type = [string](__get $cfg 'oauthAccount.organizationType')
    if (-not $org) { return '' }
    # Team/Enterprise orgs show their name; personal plans (pro, max, ...) show "Personal".
    if ($type -match 'team|enterprise') { return $org }
    return 'Personal'
  } catch { return '' }
}

# Rough electricity use of this session, in Wh (as an invariant-culture string,
# or '' with no transcript). Not a measurement: Anthropic publishes no energy
# figures, so this applies public per-token estimates (Google/OpenAI
# disclosures, Epoch AI, TokenPowerBench) to the token counts in the session
# transcript, subagent transcripts included. Treat it as an order of magnitude.
# Cached by total transcript size so an idle refresh doesn't re-parse a long
# session.
function __modelScale([string]$m) {
  if ($m -match 'haiku') { return 0.25 }
  if ($m -match 'sonnet') { return 0.5 }
  if ($m -match 'fable|mythos') { return 1.5 }
  return 1.0
}
function __energyWh() {
  $t = __field 'transcript_path'
  if (-not $t -or -not (Test-Path -LiteralPath $t -PathType Leaf)) { return '' }
  $inv = [System.Globalization.CultureInfo]::InvariantCulture
  $files = @(Get-Item -LiteralPath $t)
  $dir = [System.IO.Path]::ChangeExtension($t, $null)
  if (Test-Path -LiteralPath $dir -PathType Container) {
    $files += @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter '*.jsonl')
  }
  $size = [string](($files | Measure-Object -Property Length -Sum).Sum)

  $sid = __field 'session_id'
  if (-not $sid) { $sid = 'x' }
  $cache = Join-Path ([System.IO.Path]::GetTempPath()) "statusline-energy-$sid.txt"
  try {
    $c = (Get-Content -Raw -LiteralPath $cache).Trim().Split(' ')
    if ($c.Length -eq 2 -and $c[0] -eq $size -and $c[1]) { return $c[1] }
  } catch {}

  # A streamed response can be logged more than once, so the last entry per
  # message id wins. Case-sensitive keys, unlike a PowerShell hashtable.
  $msgs = New-Object 'System.Collections.Generic.Dictionary[string,object]'
  foreach ($f in $files) {
    foreach ($line in [System.IO.File]::ReadLines($f.FullName)) {
      if ($line.IndexOf('"usage"') -lt 0) { continue }  # cheap pre-filter
      try { $e = $line | ConvertFrom-Json } catch { continue }
      if ($null -eq $e -or (__get $e 'type') -ne 'assistant') { continue }
      $m = __get $e 'message'
      if (-not (__get $m 'usage')) { continue }
      $id = [string](__get $m 'id')
      if (-not $id) { $id = [string](__get $e 'uuid') }
      $msgs[$id] = $m
    }
  }

  # kWh per million tokens for an Opus-class model, including data-centre
  # overhead (PUE). Output (decode) dominates; prefill is far cheaper per token
  # and cache reads skip most of the compute. Smaller models scale down.
  $fallback = __field 'model.id'
  $kwh = 0.0
  foreach ($m in $msgs.Values) {
    $u = $m.usage
    $model = [string](__get $m 'model')
    if (-not $model) { $model = $fallback }
    $kwh += ( [double](__get $u 'output_tokens') * 1.0 `
            + [double](__get $u 'input_tokens') * 0.2 `
            + [double](__get $u 'cache_creation_input_tokens') * 0.25 `
            + [double](__get $u 'cache_read_input_tokens') * 0.02 ) / 1000000 * (__modelScale $model)
  }
  $wh = ($kwh * 1000).ToString('R', $inv)
  try { [System.IO.File]::WriteAllText($cache, "$size $wh") } catch {}
  return $wh
}

# "<bolt> ~12 Wh est. (~0.8 <battery>)", the battery being a ~15 Wh smartphone
# charge. Non-ASCII glyphs are built from code points (see __write above).
function __energySeg() {
  $v = __energyWh
  if (-not $v) { return '' }
  $inv = [System.Globalization.CultureInfo]::InvariantCulture
  $wh = [double]::Parse($v, $inv)
  if ($wh -ge 1000)   { $amt = ($wh / 1000).ToString('F2', $inv) + ' kWh' }
  elseif ($wh -ge 10) { $amt = $wh.ToString('F0', $inv) + ' Wh' }
  else                { $amt = $wh.ToString('F1', $inv) + ' Wh' }
  $phones = ($wh / 15).ToString('F1', $inv)
  $bolt = [string][char]0x26A1
  $approx = [string][char]0x2248
  $battery = [char]::ConvertFromUtf32(0x1F50B)
  return (__seg $C_ENERGY ($bolt + ' ~' + $amt)) + (__seg $C_LABEL (' est. (' + $approx + $phones + ' ' + $battery + ')'))
}

# Label the 5-hour figure with how long until the window resets rather than the
# window's length. Falls back to the static "5h" when resets_at is absent or
# already past: rate_limits appears only for Pro/Max after the first API
# response, and each window can be absent independently.
$__5h = __untilReset (__field 'rate_limits.five_hour.resets_at')
if (-not $__5h) { $__5h = '5h' }

# The weekly limit only shows from 80%, as a "getting close" warning: halfway
# through the week is normal and not worth the space. No reset time, since
# it's the 5h window that stops a session.
function __weeklySeg {
  $raw = __field 'rate_limits.seven_day.used_percentage'
  if ([string]::IsNullOrEmpty($raw) -or (__normInt $raw) -lt 80) { return '' }
  return (__pctSeg '7d' $raw)
}

$__parts = New-Object System.Collections.Generic.List[string]
foreach ($__p in @(
  $(if (__shown 'model')  { __seg $C_MODEL  (__field 'model.display_name') }),
  $(if (__shown 'folder') { __seg $C_DIR    (__basename (__field 'workspace.current_dir')) }),
  $(if (__shown 'branch') { __branchSeg }),
  $(if (__shown '5h')     { __pctSeg $__5h (__field 'rate_limits.five_hour.used_percentage') }),
  $(if (__shown 'weekly') { __weeklySeg }),
  $(if (__shown 'ctx')    { __ctxSeg }),
  $(if (__shown 'team')   { __seg $C_TEAM   (__team) }),
  $(if (__shown 'energy') { __energySeg }),
  $(if (__shown 'update') { __updateSeg })
)) { if ($__p) { $__parts.Add($__p) } }

__write ($__parts -join (__seg $C_SEP ' | '))

# A blank row underneath, so the permission prompt is not pressed against the
# line. Claude Code renders each output line as its own row.
#
# The spacer is a plain space wrapped in SGR resets. Claude Code trims each line
# and drops empty ones, so a bare space would vanish; the escape bytes keep the
# trim() off it. An invisible character such as U+200B also survives the trim,
# but since Claude Code 2.1.353 it is displayed literally as "<U+200B>".
__write ("`n" + (__reset) + ' ' + (__reset))

$__stdout.Flush()
exit 0
