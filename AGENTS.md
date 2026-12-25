# AGENTS.md

This repository is a small project-aware window tint for Ghostty: a zsh hook
(`ghostty-window-tint.zsh`) plus an optional GLSL border shader
(`shaders/window-tint-border.glsl`). It is a port of
https://github.com/william-ricchiuti/Wezterm-Window-Tint.

If you were handed this repo to test or release it, read `HANDOFF.md` first if
you have one (it is kept out of git).

- Keep it dependency-free: plain zsh and one shader. No external commands in
  the per-prompt path (no `git`, `python`, `sed`, etc.).
- Target the current stable Ghostty release on macOS.
- The file sources itself once more under `emulate zsh`, so the code can rely on
  zsh's default options whatever the user has set.
- Helpers return results in `$REPLY`. Never call them as `$(...)` in the prompt
  path: the background query needs to run in the shell itself, and a subshell
  costs a fork.
- Run `zsh -f -i tests/run.zsh` and `sh tests/check-shader.sh` before
  calling anything done. Add a test for every bug you fix.
- Never edit William's real `~/.zshrc` or Ghostty config without backing them up
  first, and restore them when you're finished testing unless he says otherwise.
- Do not push, tag or publish without William's explicit approval.
