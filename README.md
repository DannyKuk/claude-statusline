# Claude Code status line

A compact status line for [Claude Code](https://claude.com/claude-code), for Windows (PowerShell) and macOS/Linux (bash).

https://github.com/user-attachments/assets/873068f4-a392-4352-8bb1-3698f6a45306

## Install

**Windows** (PowerShell)

```powershell
irm https://raw.githubusercontent.com/DannyKuk/claude-statusline/main/skills/slconfig/update.ps1 | iex
```

**macOS / Linux** (needs `jq`: preinstalled on recent macOS, otherwise `brew install jq`)

```sh
curl -fsSL https://raw.githubusercontent.com/DannyKuk/claude-statusline/main/skills/slconfig/update.sh | bash
```

This installs the latest [release](https://github.com/DannyKuk/claude-statusline/releases) of the status line and the [`/slconfig`](#slconfig-skill) skill. If the status line isn't set up in `~/.claude/settings.json` yet, it prints the lines to add there. Restart Claude Code if it doesn't appear.

Or ask Claude Code to do all of it:

> Install the status line from https://github.com/DannyKuk/claude-statusline. Run the install command for my system from the README, then add the statusLine lines it prints to my ~/.claude/settings.json.

<details>
<summary>The lines for <code>settings.json</code></summary>

Windows:

```json
"statusLine": {
  "type": "command",
  "command": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"C:\\Users\\<you>\\.claude\\statusline.ps1\"",
  "refreshInterval": 60
}
```

macOS / Linux:

```json
"statusLine": {
  "type": "command",
  "command": "~/.claude/statusline.sh",
  "refreshInterval": 60
}
```

</details>

Later, `/slconfig update` gets you the newest version, see [Updating](#updating).

## What it shows

`model | folder | git branch + state | 5h rate-limit usage | weekly limit | context usage | team | energy | update notice`

- The branch carries its state: `main*` has uncommitted changes (untracked files included), `↑2` / `↓3` are commits ahead of / behind the upstream as of your last fetch (the status line never fetches), e.g. `main* ↑2↓3`. It's one `git status --no-optional-locks` call per refresh.
- The 5h label becomes a countdown to the window reset (e.g. `2h14m 37%`), falling back to `5h`.
- The weekly limit only appears once it reaches 80% (e.g. `7d 84%`), as a warning that you're getting close. Below that it stays out of the way.
- Context usage is measured against the model's full context window and shows the tokens behind it, e.g. `ctx 16% (156k/1M)`. Claude Code's own `used_percentage` can be relative to a smaller window (39% for the same session), so it's only used when the token counts are missing or you [choose it](#settings).
- Percentages: turquoise < 60%, yellow ≥ 60%, orange ≥ 80%, bold red ≥ 90%.
- Separators are dark grey ` | `; colours are 256-colour codes; `NO_COLOR` disables colour.
- Team is your Claude organization name on Team/Enterprise plans, and `Personal` on personal plans (Pro, Max, ...), whose orgs are auto-named `<email>'s Organization`. It's read from `oauthAccount.organizationName` / `organizationType` in `~/.claude.json` (it isn't in the status line JSON), and dropped when logged out or using an API key.
- Energy is a rough estimate of the session's electricity use, e.g. `⚡ ~12 Wh est. (≈0.8 🔋)`, where 🔋 is a ~15 Wh smartphone charge. It is not a measurement: Anthropic publishes no energy figures, so it applies public per-token estimates (Google/OpenAI disclosures, Epoch AI, TokenPowerBench) to the token counts in the session transcript, subagents included, scaled down for smaller models. Treat it as an order of magnitude. It's cached in the temp directory by transcript size, so idle refreshes don't re-parse the session.
- `↑ 1.2.0` at the end means a newer release is out; [`/slconfig update`](#updating) installs it. To find out, the status line asks the GitHub API for the latest release at most once a day, in the background. This is its only network request, and hiding `update` turns it off.
- Segments with no data (e.g. no git repo, no rate-limit info yet) are dropped.
- Prints a second line containing only a space wrapped in SGR resets as a spacer row.

## Settings

Optional. To turn segments off, copy [`claude-statusline.conf`](claude-statusline.conf) to `~/.claude/claude-statusline.conf` (`%USERPROFILE%\.claude\claude-statusline.conf` on Windows) and list them on the `hide` line:

```ini
hide = energy, team
```

To see context against the point where Claude Code auto-compacts instead of the full window, set:

```ini
ctx = compact
```

This shows Claude Code's own percentage and the used tokens, e.g. `ctx 39% (156k)`. The default is `ctx = full`. `/slconfig compactctx` switches between the two.

Segment names: `model`, `folder`, `branch`, `5h`, `weekly`, `ctx`, `team`, `energy`, `update` (case doesn't matter; `#` starts a comment). Hidden segments aren't computed at all, so hiding `energy` also skips reading the transcript. Without the file everything is shown. Changes apply on the next refresh. `STATUSLINE_CONFIG=<path>` reads a different file.

```sh
curl -fsSL https://raw.githubusercontent.com/DannyKuk/claude-statusline/main/claude-statusline.conf -o ~/.claude/claude-statusline.conf
```

### `/slconfig` skill

Or let Claude edit the file with the [`slconfig`](skills/slconfig/SKILL.md) skill:

| Command | What it does |
|---|---|
| `/slconfig` | lists what's on and off |
| `/slconfig energy` | hides or shows a segment; name several to toggle each |
| `/slconfig compactctx` | switches the context percentage between the full window and auto-compact |
| `/slconfig update` | installs the latest version, see [Updating](#updating) |

Plain requests like "hide the energy segment" work too. The settings file is created from the template when needed.

## Updating

Run `/slconfig update`. It shows the patch notes since your version, then installs the latest [release](https://github.com/DannyKuk/claude-statusline/releases) of the status line script and the skill. `/slconfig update check` only shows the notes.

- Your `claude-statusline.conf` is never touched.
- The previous files are kept in `~/.claude/backups/`.
- If you edited the script or the skill yourself, nothing is replaced until you confirm.

It also works without Claude: `bash ~/.claude/skills/slconfig/update.sh`, or `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\.claude\skills\slconfig\update.ps1"` on Windows.

Installed before 1.0.0? Run the [install command](#install) once to get the update command. It replaces the installed files, edited or not, after backing them up.

## Releasing

Users install and update from GitHub releases, and the release text is their patch notes. For every change to the scripts or the skill, set the same `# version:` in `statusline.sh` and `statusline.ps1`, merge, then publish a release tagged `v<version>` from `main`.

## Testing

Pipe sample JSON into the script:

```sh
echo '{"model":{"display_name":"Opus"},"workspace":{"current_dir":"'"$PWD"'"},"context_window":{"used_percentage":42}}' | ~/.claude/statusline.sh
```

`STATUSLINE_CLOCK_OVERRIDE=<unix seconds>` pins the clock for countdown testing.
