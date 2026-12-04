# AGENTS.md

This repository is a small project-aware window tint for Ghostty: a zsh hook
(`ghostty-window-tint.zsh`) plus an optional GLSL border shader
(`shaders/window-tint-border.glsl`). It is a port of
https://github.com/william-ricchiuti/Wezterm-Window-Tint.

If you were handed this repo to test or release it, read `HANDOFF.md` first.

- Keep it dependency-free: plain zsh and one shader. No external commands in
  the per-prompt path (no `git`, `python`, `sed`, etc.).
- Target the current stable Ghostty release on macOS.
- Run `zsh -f -i tests/run.zsh` and `sh tests/check-shader.sh` before
  calling anything done. Add a test for every bug you fix.
- Never edit William's real `~/.zshrc` or Ghostty config without backing them up
  first, and restore them when you're finished testing unless he says otherwise.
- Do not push, create the GitHub repo, tag, or publish without William's explicit approval.
