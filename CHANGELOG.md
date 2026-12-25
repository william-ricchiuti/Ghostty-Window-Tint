# Changelog

## Unreleased

Colors you already have don't change, and new projects get the same colors as
before until all 12 are taken. Run only in automated tests on Linux so far, not
in Ghostty itself.

Fixed:

- Common zsh settings no longer break the script: `noclobber`, `nounset`,
  `extended_glob`, `ksh_arrays`, `ksh_glob`, `sh_glob`, `bash_rematch`,
  `warn_create_global` and aliases for `print`, `rm` or `mkdir`. The script no
  longer overwrites your `$REPLY` or `$match`.
- If Ghostty's background is not known yet, the background is left alone and
  asked for again at the next prompt. The script used to assume `#282c34`, which
  made light themes unreadable. This could happen on a slow connection, and with
  Powerlevel10k's instant prompt (found by reading its code, not by running it).
- A late answer from the terminal is used instead of typed into the prompt, unless
  a command is already running when it comes.
  Arrow keys, a paste, Backspace or Ctrl-C during the first prompt no longer leave
  junk on the command line.
- A shell started in a deleted folder, for example with `exec zsh`, no longer hangs.
- Colors are picked the same way in languages with a decimal comma, such as German.
  Two of the first 12 projects could get the same color there.
- Backslashes typed or pasted during the first prompt are kept. `My\ File` used to
  come back as two words, and `\*` as a bare `*`.
- The terminal's answer (`^[]11;rgb:...`) no longer shows on screen now and then
  when a new shell starts on a busy machine.
- `ghostty-tint on` and `ghostty-tint reset` ask for the background again. Use
  `ghostty-tint on` after switching between a light and a dark theme.
- `GHOSTTY_TINT_BASE`, `GHOSTTY_TINT_STRENGTH` and `GHOSTTY_TINT_PALETTE` are
  checked when the script loads. A mistake is reported once instead of printing
  an error or a wrong color at every prompt. `#rgb` colors work.
- `GHOSTTY_TINT_STRENGTH=0` in a running shell gives the background back.
- Running the tests no longer deletes your saved colors when `XDG_STATE_HOME` or
  `GHOSTTY_TINT_STATE` is exported in your shell.
- Shells that start at the same moment no longer pick the same color.
- A palette shorter than the one used before no longer prints errors.
- A state file that can't be written no longer prints errors.
- A path with a newline keeps its color.
- With a custom palette of evenly spaced hues, colors are now picked in the same
  order as in the WezTerm plugin. Rounding could change the order.
- `ghostty-tint reset --help` no longer resets. Unknown arguments print the usage.
- `ghostty-tint status` no longer shortens another home folder whose name starts
  the same as yours.
- The script stays off in other terminals started from Ghostty, in GNU screen
  and with `TERM=dumb`.

Changed:

- When all 12 colors are taken, a new project gets the color of a folder that no
  longer exists, then the least used color. It was picked by hash.

Added:

- Tab completion for `ghostty-tint`, and `ghostty-tint --help`.
- README: how to download, update and uninstall, and the `GHOSTTY_TINT_STATE`
  setting. The border needs Ghostty 1.3.0, not 1.2.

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
