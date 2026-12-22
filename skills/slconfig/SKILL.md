---
name: slconfig
description: Use when the user runs /slconfig, or asks to show, hide, list or turn on/off segments of the claude-statusline status line (model, folder, branch, 5h, weekly, ctx, team, energy), or to measure context against the full window or the auto-compact window.
argument-hint: "[segment...]"
---

# claude-statusline settings

The status line from https://github.com/DannyKuk/claude-statusline reads one
settings file: `~/.claude/claude-statusline.conf`
(`%USERPROFILE%\.claude\claude-statusline.conf` on Windows). Only edit that
file; never `settings.json` or the status line script.

## Format

`#` starts a comment, at the start of a line or after a value. There are
two settings:

```ini
hide = energy, team
ctx = compact
```

`ctx` is `full` (the default: percentage of the model's whole context window)
or `compact` (Claude Code's own percentage, which can be relative to the
smaller window where it auto-compacts). The last `ctx` line wins.

A `hide` line is a non-comment line whose text before the first `=` is `hide`
(any case, any spacing). The template's comment `# ... e.g.  hide = energy, team`
is not one. No file, or an empty `hide =`, shows everything.

| Segment  | What it is                                  |
|----------|---------------------------------------------|
| `model`  | model name                                  |
| `folder` | current folder                              |
| `branch` | git branch and its state (`*`, ↑/↓)          |
| `5h`     | 5-hour rate limit usage / reset countdown   |
| `weekly` | weekly rate limit, only shown from 80% (`7d`) |
| `ctx`    | context window usage                        |
| `team`   | Claude organization (or "Personal")         |
| `energy` | session energy estimate (⚡ Wh, 🔋)          |

## Commands

- **`/slconfig`** (no arguments): read the file and list every segment as
  on or off. If the file doesn't exist, everything is on; don't create it.
- **`/slconfig <segment>...`** toggles each named segment: hidden ones
  come back, shown ones are hidden. Other segments stay as they are.
- Plain requests say which way ("hide the energy thing", "turn the 5 hour
  limit back on"), so they only hide or only show, never toggle. The same
  goes for arguments like `/slconfig hide energy`. A segment already in the
  requested state stays as it is.
- **`/slconfig ctx full`** or **`/slconfig ctx compact`**, or a plain request
  ("show context against auto-compact"), sets the `ctx` line: replace its
  value, or append the line if there is none (create a missing file from the
  template first). Leave the `hide` line alone, and reply with the new mode.

## Updating the file

1. Map each requested segment to a name from the table (case-insensitive;
   "5 hour limit" is `5h`, "weekly limit" or "7d" is `weekly`, "context" is
   `ctx`). If any can't be mapped, change nothing and create nothing: say
   which are unknown and list the valid names.
   A segment named twice counts once.
2. Read the current hidden set from all `hide` lines (lower-cased, unknown
   names dropped; no file means nothing hidden), then apply the toggle, hide
   or show.
3. If the hidden set didn't change, write nothing and create nothing; say the
   segments were already in that state and give only the on/off line from
   step 6.
4. If the file is missing, create it with this template first:

   ```ini
   # Settings for claude-statusline
   # https://github.com/DannyKuk/claude-statusline
   #
   # Segments: model, folder, branch, 5h, weekly, ctx, team, energy
   # List the ones to hide, comma-separated, e.g.  hide = energy, team
   hide =

   # What the ctx percentage is measured against:
   #   full     the model's whole context window, e.g. ctx 16% (156k/1M)
   #   compact  Claude Code's own percentage, which can be relative to the smaller
   #            window where it auto-compacts, e.g. ctx 39% (156k)
   ctx = full
   ```

5. Write the new hidden set as `hide = a, b` in table order. It replaces the first `hide` line,
   inline comment included; delete any other `hide` lines; leave every other
   line exactly as it is. No `hide` line yet: append one. Showing everything
   leaves `hide =` empty; keep the file.
6. Reply with all eight segments as on/off in one line (e.g.
   `model on · ... · energy off`), and that it applies on the status line's
   next refresh.
