#!/usr/bin/env bash
# Installs claude-statusline (the status line script and the slconfig skill), or
# updates it to the latest GitHub release and prints the patch notes since the
# installed one.
#
#   curl -fsSL <raw url of this file> | bash    install, or replace an old install
#   update.sh           update
#   update.sh --check   only show what's new
#   update.sh --force   update even if installed files were edited
#
# Exit codes: 0 done or already up to date, 1 failed (nothing changed unless it
# says so), 3 installed files were edited, so nothing was changed.
# Needs curl and jq. STATUSLINE_SCRIPT=<path> if the script lives elsewhere.

api=${STATUSLINE_API:-https://api.github.com/repos/DannyKuk/claude-statusline}
raw=${STATUSLINE_RAW:-https://raw.githubusercontent.com/DannyKuk/claude-statusline}

fail() { echo "Update failed: $*" >&2; exit 1; }
get() { curl -fsSL --max-time 20 "$1" -o "$2" 2>/dev/null; }
same() { cmp -s <(tr -d '\r' <"$1") <(tr -d '\r' <"$2"); }
version_of() { sed -n 's/^# version: *\([0-9][0-9.]*\).*/\1/p' "$1" 2>/dev/null | head -1; }

# In a function so bash has read all of it before this file is replaced, and so a
# download cut off halfway runs nothing.
main() {
  local check='' force='' a
  for a in "$@"; do
    case $a in
      --check) check=1 ;;
      --force) force=1 ;;
      *) fail "unknown option $a" ;;
    esac
  done
  command -v curl >/dev/null || fail 'curl is not installed'
  command -v jq >/dev/null || fail 'jq is not installed'

  local skill script fresh=''
  if [ -f "${BASH_SOURCE[0]}" ]; then
    skill=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || fail 'cannot find the skill folder'
  else
    # Piped into bash. Installing replaces whatever is there; the previous files
    # are backed up.
    skill=$HOME/.claude/skills/slconfig
    force=1
  fi
  script=${STATUSLINE_SCRIPT:-$HOME/.claude/statusline.sh}
  [ -f "$script" ] || fresh=1

  tmp=$(mktemp -d) || fail 'cannot create a temporary folder'
  trap 'rm -rf "$tmp"' EXIT

  local current latest
  current=$(version_of "$script")
  get "$api/releases?per_page=100" "$tmp/releases.json" || fail 'cannot reach GitHub'
  jq -r --arg cur "${current:-0.0.0}" '
    def v: ltrimstr("v") | split(".") | map(tonumber);
    [.[] | select((.draft or .prerelease) | not)
         | select(.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))]
    | sort_by(.tag_name | v) | reverse
    | (.[0].tag_name // ""),
      (.[] | select((.tag_name | v) > ($cur | v)) | "\n## \(.tag_name | ltrimstr("v"))\n\(.body // "")")
  ' "$tmp/releases.json" 2>/dev/null | tr -d '\r' >"$tmp/out" || fail 'cannot read the release list'
  latest=$(head -1 "$tmp/out"); latest=${latest#v}
  [ -n "$latest" ] || fail 'no releases found'
  tail -n +2 "$tmp/out" >"$tmp/notes"

  if [ -z "$fresh" ] && [ ! -s "$tmp/notes" ] && [ -z "$force" ]; then
    echo "claude-statusline $current is up to date."
    return 0
  fi
  if [ -n "$fresh" ]; then
    echo "claude-statusline $latest (not installed yet)"
  else
    echo "claude-statusline ${current:-(unknown version)} -> $latest"
    cat "$tmp/notes"
    echo
  fi
  [ -n "$check" ] && return 0

  # Installed path and its path in the repo, in matching order.
  local dest=("$script" "$skill/SKILL.md" "$skill/update.sh" "$skill/update.ps1")
  local src=(statusline.sh skills/slconfig/SKILL.md skills/slconfig/update.sh skills/slconfig/update.ps1)
  local i edited=()

  # Download everything before touching anything.
  for i in "${!src[@]}"; do
    get "$raw/v$latest/${src[i]}" "$tmp/new$i" && [ -s "$tmp/new$i" ] || fail "cannot download ${src[i]}"
  done
  [ "$(version_of "$tmp/new0")" = "$latest" ] || fail "the downloaded script is not version $latest"

  # A file that differs from its own release was edited by hand. One that can't
  # be compared counts as edited too.
  if [ -z "$force" ] && [ -z "$fresh" ]; then
    for i in "${!src[@]}"; do
      [ -f "${dest[i]}" ] || continue
      if [ -z "$current" ] || ! get "$raw/v$current/${src[i]}" "$tmp/old" || ! same "$tmp/old" "${dest[i]}"; then
        edited+=("${dest[i]}")
      fi
    done
    if [ ${#edited[@]} -gt 0 ]; then
      echo 'Not updated. These files differ from the released version:'
      printf '  %s\n' "${edited[@]}"
      echo 'Run again with --force to replace them (a backup is kept).'
      return 3
    fi
  fi

  local backup kept=''
  backup="$HOME/.claude/backups/claude-statusline-${current:-unknown}-$(date +%Y%m%d%H%M%S)"
  for i in "${!src[@]}"; do
    [ -f "${dest[i]}" ] || continue
    mkdir -p "$backup" && cp -p "${dest[i]}" "$backup/" || fail "cannot back up ${dest[i]}"
    kept=" Previous files: $backup"
  done
  # Copy next to the target, then rename, so no refresh sees half a script.
  for i in "${!src[@]}"; do
    mkdir -p "$(dirname "${dest[i]}")" &&
      cp "$tmp/new$i" "${dest[i]}.new" &&
      { [[ ${dest[i]} != *.sh ]] || chmod +x "${dest[i]}.new"; } &&
      mv -f "${dest[i]}.new" "${dest[i]}" ||
      fail "cannot replace ${dest[i]}.$kept"
  done
  if [ -n "$fresh" ]; then echo "Installed $latest.$kept"; else echo "Updated to $latest.$kept"; fi

  local settings="$HOME/.claude/settings.json"
  if ! grep -qF "$(basename "$script")" "$settings" 2>/dev/null; then
    printf '\nTo turn it on, add this to %s:\n\n' "$settings"
    printf '"statusLine": {\n  "type": "command",\n  "command": "%s",\n  "refreshInterval": 60\n}\n' "${STATUSLINE_SCRIPT:-~/.claude/statusline.sh}"
  fi
  return 0
}

main "$@"; exit
