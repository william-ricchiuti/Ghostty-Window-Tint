# Ghostty Window Tint

Running several projects or AI agents in [Ghostty](https://ghostty.org/) side by
side? Each project gets its own color, automatically, so you can tell your panes
apart at a glance. Ported from
[Wezterm-Window-Tint](https://github.com/william-ricchiuti/Wezterm-Window-Tint).
There is also a version for Hyper:
[hyper-windowtint](https://github.com/william-ricchiuti/hyper-windowtint).

![Three Ghostty windows, each tinted with its project's color](docs/screenshot.png)

A project is the nearest folder with a `.git`, or the folder itself. Each one
gets a color from the same 12-color palette. Ghostty then shows that color in
three places:

- **Background and titlebar:** your background, blended slightly toward the project color.
- **Border:** a thin border around each pane in the project color. It fades when the pane loses focus. This one is optional.
- **Cursor:** the project color.

`cd` into another repo and the window changes color at the next prompt.

![cd between three projects: the background, titlebar, border and cursor change color](docs/cd-demo.gif)

## How it works

Ghostty has no plugin API that can recolor a window when its directory changes.
This port does the work in the shell instead and sends Ghostty standard color
escape sequences:

| Sequence | Effect in Ghostty |
| --- | --- |
| `OSC 11` set background | Pane background changes. On macOS the titlebar can follow it (see below). |
| `OSC 12` set cursor color | Cursor changes. Ghostty also passes this color to custom shaders as `iCursorColor`. |

The border is a small Ghostty custom shader that reads `iCursorColor` and draws
an edge in that color.

To blend with your real background, the script resets the background and asks
Ghostty for it once per shell (`OSC 11 ;?`, usually 1 to 3 ms). If no answer
comes, it leaves the background alone and only colors the cursor and border.
Set `GHOSTTY_TINT_BASE` to skip the question.

## Install

Needs zsh. The border needs Ghostty 1.3.0 or newer: older versions can't compile
the shader and show no border and no message. Tested by hand only on Ghostty
1.3.1 on macOS.

1. Download it and copy the files:

   ```sh
   git clone https://github.com/william-ricchiuti/ghostty-window-tint.git
   cd ghostty-window-tint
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

   The border is 6 pixels wide and is drawn over the edge of the pane. If it
   touches your text, add `window-padding-x = 6` and `window-padding-y = 6`, or
   lower `BORDER_PX` at the top of the shader.

Open a new Ghostty window.

### Update

In the folder you cloned, run `git pull`, then the two `cp` lines from step 1
again. Open a new window, or run `exec zsh` in the open ones.

The second `cp` replaces the shader. If you changed `BORDER_PX` or
`UNFOCUSED_FADE` in it, write your values down first and set them again.

### Uninstall

1. Remove the `source` line and any `GHOSTTY_TINT_...` lines from `~/.zshrc`, and
   the two `custom-shader` lines from your Ghostty config.
2. Delete the files:

   ```sh
   rm ~/.config/ghostty/ghostty-window-tint.zsh
   rm ~/.config/ghostty/shaders/window-tint-border.glsl
   rm -r ~/.local/state/ghostty-window-tint
   ```

## Settings

Set these in `~/.zshrc` before the `source` line:

```zsh
GHOSTTY_TINT_STRENGTH=0.12        # 0 to 1, how strongly the background is tinted
GHOSTTY_TINT_BASE='#1e1e2e'       # your normal background; default: asked from Ghostty
GHOSTTY_TINT_PALETTE=('rose:#fb7185' 'sky:#38bdf8' 'lime:#a3e635')
GHOSTTY_TINT_STATE=~/.local/state/ghostty-window-tint/assignments   # where colors are saved
```

Strength 0 turns off the background and titlebar tint only. The cursor and the
border keep the project color. Colors can be `#rrggbb` or `#rgb`.

A mistake is reported once. A strength that is not a number becomes 0.12, and one
outside 0 to 1 becomes 0 or 1. A palette entry that is not a color is skipped. If
the base is not a color, Ghostty is asked instead.

Border thickness (`BORDER_PX`) and the unfocused fade (`UNFOCUSED_FADE`) are
constants at the top of the shader.

## Commands

```sh
ghostty-tint status   # color name, hex, and project root for this shell
ghostty-tint reset    # forget all project -> color assignments
ghostty-tint off      # restore Ghostty's normal colors in this shell
ghostty-tint on       # tint again, and ask Ghostty for its background again
```

After `reset`, other open windows keep their old color until you go to another
project there or open a new shell.

## What it looks like in practice

Version 0.1.0, tested by hand on Ghostty 1.3.1, macOS 27.2.1. Later changes have
only been run in automated tests that play the part of the terminal.

| Situation | Result |
| --- | --- |
| `cd` into a repo, a second repo, a subfolder | Changes at the next prompt; subfolders keep the repo's color |
| Non-git folder, `~`, `/` | Each gets its own color, no errors |
| New tab or window in the same repo | Same color (assignments are shared) |
| Splits in different repos | Each pane has its own border; the unfocused one fades; the titlebar follows the focused pane if that pane touches the top edge, otherwise the top left pane |
| Window loses focus | Border fades, also with `custom-shader-animation = false` |
| Light theme, `background-opacity < 1` | The tint is blended with your real background and keeps the opacity. The cursor and border are faint on a light theme (see below) |
| vim, nvim, less, htop, Claude Code | Colors stay during and after |
| `exec zsh` in a tinted pane | No double tint |
| Quick terminal | Tinted like any other pane |
| Ten shells in ten new repos at once | State file intact. Different colors for each since the lock added after 0.1.0 (automated test) |
| Typing before the first prompt | Typed commands run; a half-typed line stays on the command line |

### Titlebar per `macos-titlebar-style`

| Style | Titlebar |
| --- | --- |
| `transparent` (default) | Follows the tint live |
| `tabs` | Follows the tint live |
| `native` | Stays the system color; only the pane is tinted |
| `hidden` | No titlebar; the tinted pane goes to the top edge |

## Resource use

Measured with version 0.1.0 on a MacBook Pro (Apple M3 Pro, 18 GB, built-in 120 Hz display),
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

## How colors are picked

- A new project gets the free color that differs most from the ones already in use.
- Colors are saved, so every window agrees and they survive a restart. A project
  never changes color by itself.
- Every folder you stop in counts as a project, also outside a repo (`~`,
  Downloads), and so does each worktree and submodule.
- When all 12 are taken, a new project gets a color of a folder that no longer
  exists, or else the color used by the fewest projects. Folders under `/Volumes`
  always count as existing, because a network disk that went away would hang the
  prompt. Run `ghostty-tint reset` to start over.

## Known limitations

- **zsh only.** No bash or fish yet.
- **tmux:** the script turns itself off inside tmux (it would need passthrough
  wrapping). The tint of the pane tmux was started from stays as it was.
- **SSH:** the tint of the local project stays until you return, unless the
  script is also installed on the remote machine. Not tested on a real remote host.
- **Switching between light and dark:** a shell that is already open keeps
  the tint of the old background, which can make text unreadable. Run
  `ghostty-tint on` in that shell. New shells are right by themselves, unless you
  set `GHOSTTY_TINT_BASE`.
- **Light themes:** the cursor and border are hard to see.
- **Text contrast:** the tint lowers it a little. If text gets hard to read, which
  is most likely in a low-contrast theme like Solarized Dark, lower
  `GHOSTTY_TINT_STRENGTH`.
- **Similar colors.** Some colors look nearly the same to color-blind people. In
  a simulation: sky and fuchsia, amber and lime, and indigo and violet with
  deuteranopia; indigo, violet and fuchsia with protanopia. Use
  `ghostty-tint status` for the name, or set your own `GHOSTTY_TINT_PALETTE`.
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
- **Typing during the 1 to 3 ms background question** at the first prompt:
  letters are put back on the command line, but Enter, arrow keys and Ctrl-C are
  ignored, so you'd press them again. If the terminal doesn't answer, this lasts
  0.3 seconds, at two prompts.
- **Symlinks:** a repo opened through a symlink counts as another project.

## Differences from the WezTerm plugin

- **Colors persist.** The WezTerm plugin forgets them when WezTerm quits.
- **Updates at the prompt,** not on a timer.
- **No status badge.** Ghostty has no status bar. Use `ghostty-tint status` instead.
- **Tint is per pane.** Each split keeps its own project color. The titlebar
  follows the focused pane if it touches the top edge.

## Tests

```sh
zsh -n ghostty-window-tint.zsh
zsh -f -i tests/run.zsh        # unit tests, plus end-to-end tests in a pseudo-terminal
sh tests/check-shader.sh       # compiles the shader with Ghostty's own prefix (needs glslang, curl)
```

## License

MIT
