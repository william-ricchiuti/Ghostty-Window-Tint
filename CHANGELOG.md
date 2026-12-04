# Changelog

## 0.1.0 - 2026-12-04

First release. A port of Wezterm-Window-Tint to Ghostty: a zsh prompt hook
that tints the background and titlebar (OSC 11) and the cursor (OSC 12) by
project, plus an optional border shader that reads the cursor color.

Verified on Ghostty 1.3.1, macOS 27.2.1, Apple M3 Pro.

Fixed during macOS testing, before release:

- The background query never ran, so every shell blended with a hardcoded
  `#282c34`. On a light theme this gave a dark background with dark text.
- `ghostty-tint off` left the border shader showing the old project color.
- A command typed before the first prompt could be read by the background
  query. It now runs normally and the query waits for the next prompt.
- Only the prompt hook asks Ghostty for the background. A typed-ahead
  `ghostty-tint status` printed the raw reply (`^[]11;rgb:...`) on screen.
- The prompt hook no longer forks subshells. A new project costs about 0.6 ms
  instead of up to 30 ms.
- `ghostty-tint status` right after `cd` on the same line showed the previous
  project.
- Two shells adding the same new project at once now agree on its color.
