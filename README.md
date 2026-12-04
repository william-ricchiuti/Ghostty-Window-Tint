# Ghostty Window Tint

Project-aware window tinting for [Ghostty](https://ghostty.org/), ported from
[Wezterm-Window-Tint](https://github.com/william-ricchiuti/Wezterm-Window-Tint).

Each project (the git root of the current directory, or the directory itself
outside a repo) gets a color from the same 12-color palette. Ghostty then shows
that color in three places:

- **Titlebar and background:** a dark blend of the project color.
- **Border:** a thin project-colored border around each pane. It fades when the pane loses focus. This one is optional.
- **Cursor:** the project color.

`cd` into another repo and the window changes color at the next prompt.

## Why it works differently from the WezTerm version

Ghostty has no plugin or scripting API, so nothing inside Ghostty can watch
directories and recolor the window. This port does the work in the shell
instead and sends Ghostty standard color escape sequences:

| Sequence | Effect in Ghostty |
| --- | --- |
| `OSC 11` set background | Pane background changes. On macOS, the default `transparent` titlebar follows it live. |
| `OSC 12` set cursor color | Cursor changes. Ghostty also passes this color to custom shaders as `iCursorColor`. |

The border is a small Ghostty custom shader that reads `iCursorColor` and draws an edge in that color.

## Install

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

3. Optional border: add to `~/.config/ghostty/config`:

   ```
   custom-shader = ~/.config/ghostty/shaders/window-tint-border.glsl
   custom-shader-animation = false
   ```

   `custom-shader-animation = false` matters because the shader is static.
   Without it, Ghostty redraws the focused pane every frame for nothing.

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

## Differences from the WezTerm plugin

- **Colors persist.** Assignments are stored in
  `~/.local/state/ghostty-window-tint/assignments`, so every shell and new window
  agrees on a project's color, and colors survive restarts. In WezTerm they
  reshuffled on restart. Run `ghostty-tint reset` to reshuffle.
- **Updates at the prompt.** The color changes at the next prompt, not on a timer.
- **No status badge.** Ghostty has no status bar. Use `ghostty-tint status` instead.
- **Tint is per pane.** Each split keeps its own project color, and the titlebar
  follows whichever pane is focused.
- **Shell support.** zsh only for now. The script skips itself inside tmux, which needs
  escape-sequence passthrough, and over SSH the remote shell doesn't run it.
- **Cursor and border are linked.** The border reads the cursor color, so a
  program that changes the cursor color changes the border too until the next prompt.

## License

MIT
