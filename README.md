# Ghostty Window Tint

Running several projects or AI agents in [Ghostty](https://ghostty.org/) side by
side? Each project gets its own color, automatically, so you can tell your panes
apart at a glance. Ported from
[Wezterm-Window-Tint](https://github.com/william-ricchiuti/Wezterm-Window-Tint).

![Three Ghostty windows, each tinted with its project's color](docs/screenshot.png)

Each project (the git root of the current directory, or the directory itself
outside a repo) gets a color from the same 12-color palette. Ghostty then shows
that color in three places:

- **Background and titlebar:** your background, blended slightly toward the project color.
- **Border:** a thin border around each pane in the project color. It fades when the pane loses focus. This one is optional.
- **Cursor:** the project color.

`cd` into another repo and the window changes color at the next prompt.

![cd between three projects: the background, titlebar, border and cursor change color](docs/cd-demo.gif)

## How it works

Ghostty has no plugin or scripting API, so nothing inside Ghostty can watch
directories and recolor the window. This port does the work in the shell
instead and sends Ghostty standard color escape sequences:

| Sequence | Effect in Ghostty |
| --- | --- |
| `OSC 11` set background | Pane background changes. On macOS the titlebar follows it (see below). |
| `OSC 12` set cursor color | Cursor changes. Ghostty also passes this color to custom shaders as `iCursorColor`. |

The border is a small Ghostty custom shader that reads `iCursorColor` and draws
an edge in that color.

To blend with your real background, the script resets the background and asks
Ghostty for it once per shell (`OSC 11 ;?`, usually 1 to 3 ms). Set
`GHOSTTY_TINT_BASE` to skip the question.

## Install

Needs zsh and Ghostty 1.2 or newer. Tested on Ghostty 1.3.1 on macOS.

1. Copy the files:

   ```sh
   mkdir -p ~/.config/ghostty/shaders
   cp ghostty-window-tint.zsh ~/.config/ghostty/
   cp shaders/window-tint-border.glsl ~/.config/ghostty/shaders/
   ```

2. Add to `~/.zshrc`:

   ```zsh
   source ~/.config/ghostty/ghostty-window-tint.zsh
   ```

3. Optional border: add to your Ghostty config
   (`~/.config/ghostty/config` or
   `~/Library/Application Support/com.mitchellh.ghostty/config.ghostty`):

   ```
   custom-shader = ~/.config/ghostty/shaders/window-tint-border.glsl
   custom-shader-animation = false
   ```

   The border costs about 16% of one CPU core while Ghostty is focused. Read
   [Resource use](#resource-use) before you turn it on if you care about battery.

Open a new Ghostty window.

## Settings

Set these in `~/.zshrc` before the `source` line:

```zsh
GHOSTTY_TINT_STRENGTH=0.12        # 0..1, how strongly the bg/titlebar is tinted; 0 = off
GHOSTTY_TINT_BASE='#1e1e2e'       # your normal background; default: asked from Ghostty
GHOSTTY_TINT_PALETTE=(rose:#fb7185 sky:#38bdf8 lime:#a3e635)
```

Border thickness and the unfocused fade are constants at the top of the shader.

## Commands

```sh
ghostty-tint status   # color name, hex, and project root for this shell
ghostty-tint reset    # forget all project -> color assignments
ghostty-tint off      # restore Ghostty's normal colors in this shell
ghostty-tint on
```

## What it looks like in practice

Tested by hand on Ghostty 1.3.1, macOS 27.2.1:

| Situation | Result |
| --- | --- |
| `cd` into a repo, a second repo, a subfolder | Changes at the next prompt; subfolders keep the repo's color |
| Non-git folder, `~`, `/` | Each gets its own color, no errors |
| New tab or window in the same repo | Same color (assignments are shared) |
| Splits in different repos | Each pane has its own border; the unfocused one fades; the titlebar follows the focused pane |
| Window loses focus | Border fades, also with `custom-shader-animation = false` |
| Light theme, `background-opacity < 1` | Works; the tint is blended with your real background and keeps the opacity |
| vim, nvim, less, htop, Claude Code | Colors stay during and after |
| `exec zsh` in a tinted pane | No double tint |
| Quick terminal | Tinted like any other pane |
| Ten shells in ten new repos at once | State file intact; first 12 projects get 12 different colors |
| Typing before the first prompt | Typed commands run; a half-typed line stays on the command line |

### Titlebar per `macos-titlebar-style`

| Style | Titlebar |
| --- | --- |
| `transparent` (default) | Follows the tint live |
| `tabs` | Follows the tint live |
| `native` | Stays the system color; only the pane is tinted |
| `hidden` | No titlebar; the tinted pane goes to the top edge |

## Resource use

Measured on a MacBook Pro (Apple M3 Pro, 18 GB, built-in 120 Hz display),
macOS 27.2.1, Ghostty 1.3.1, zsh 5.9. One window, idle at a prompt.

**The zsh hook costs almost nothing.** **The border shader costs about 16% of
one CPU core whenever the window is focused**, because of how Ghostty 1.3.1
redraws custom shaders on macOS (details below).

| | A: no tint | B: hook only | C: hook + border | D: hook + border, animation on |
| --- | --- | --- | --- | --- |
| Ghostty CPU, focused, idle | 1.5% | 1.5% | 16% | 16% |
| Ghostty CPU, focused, idle, `window-vsync = false` | | 0.4% | 0.6% | 16% |
| Ghostty CPU, window not focused | 0% | 0% | 0% | 0% |
| Ghostty CPU while typing (10 keys/s) | 2.8% | 2.8% | 16% | 16% |
| Energy Impact, focused, idle (`top` POWER) | 1.6 | 1.5 | 16 | 16 |
| 2,000,000 lines of output | 2.09 s | 2.08 s | 2.10 s | 2.12 s |

C uses `custom-shader-animation = false`, D uses `true` (Ghostty's default).

Shell side, measured in zsh:

| | Cost |
| --- | --- |
| Shell startup (`zsh -i -c exit`, hyperfine, 300 runs) | +0.4 ms (10.4 → 10.8 ms) |
| Prompt in the same project | 0.03 ms |
| Prompt in another known project | 0.16 ms |
| Prompt in a new project (0, 6, 11 projects already assigned) | 0.5 to 0.6 ms |
| First prompt of a new shell, including the background question | 2 to 3 ms typical, 7.5 ms worst of 17 shells; the 300 ms timeout was never hit |

### Why the border costs CPU

On macOS, Ghostty draws in step with the display while a window is focused.
In 1.3.1 any custom shader makes every one of those frames a full redraw, so
`custom-shader-animation = false` doesn't help unless vsync is off. A trivial
pass-through shader measured the same 16%; it is not this shader's math.
When the window is not focused the cost drops to zero.

Options, best for battery first:

1. Skip the border. The background, titlebar and cursor tint cost nothing measurable.
2. Keep the border and accept about 16% of one core while Ghostty is the focused app.
3. Add `window-vsync = false`. This brings the border to 0.6%, but Ghostty's
   documentation warns that turning vsync off on macOS 14.4 and later can cause
   kernel panics, and issues with some external displays. Use it at your own risk.

GPU use could not be isolated without `sudo powermetrics`; system-wide GPU
utilization (from `ioreg`, shared with other apps) was about 2% for A, 21% for
C and D, and 5% for C with vsync off.

## Known limitations

- **zsh only.** No bash or fish yet.
- **tmux:** the script turns itself off inside tmux (it would need passthrough
  wrapping). The tint of the pane tmux was started from stays as it was.
- **SSH:** the remote shell doesn't run the script, so the tint of the local
  project stays until you return. Not tested on a real remote host yet.
- **Updates at the prompt.** A `cd` inside a running program, or a long-running
  command, doesn't change the color until the next prompt.
- **Cursor and border are linked.** The border reads the cursor color, so a
  program that changes the cursor color changes the border too until the next
  prompt. The script also replaces any `cursor-color` from your config while
  it is on.
- **A colorful `cursor-color` in your config draws a border** in panes the
  script doesn't touch (for example after `ghostty-tint off`), because the
  shader can't tell it apart from a project color. Gray cursors are ignored.
- **Ghostty keeps a stale `iCursorColor`** after a cursor color reset.
  `ghostty-tint off` works around it by setting a gray cursor and resetting it
  for real when the next command starts.
- **Typing during the 1 to 3 ms background question** at the first prompt: a
  key you press in that window is put back on the command line, but an Enter
  pressed in it is not replayed, so you'd press it again.
- **More than 12 projects** reuse colors. Run `ghostty-tint reset` to start over.

## Differences from the WezTerm plugin

- **Colors persist.** Assignments are stored in
  `~/.local/state/ghostty-window-tint/assignments`, so every shell and new window
  agrees on a project's color, and colors survive restarts. In WezTerm they
  reshuffled on restart. Run `ghostty-tint reset` to reshuffle.
- **Updates at the prompt,** not on a timer.
- **No status badge.** Ghostty has no status bar. Use `ghostty-tint status` instead.
- **Tint is per pane.** Each split keeps its own project color, and the titlebar
  follows whichever pane is focused.

## Development

```sh
zsh -n ghostty-window-tint.zsh
zsh -f -i tests/run.zsh        # unit tests, plus end-to-end tests in a pseudo-terminal
sh tests/check-shader.sh       # compiles the shader with Ghostty's own prefix (needs glslang, curl)
```

## License

MIT
