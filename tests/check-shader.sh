#!/bin/sh
# Compile-check the border shader the way Ghostty does: Ghostty's shadertoy
# prefix (uniform declarations) + our shader, validated by glslang.
# Needs: glslangValidator (brew install glslang / apt install glslang-tools), curl.
set -eu

GHOSTTY_REF="${GHOSTTY_REF:-v1.3.1}"   # the release this was tested on
PREFIX_URL="https://raw.githubusercontent.com/ghostty-org/ghostty/${GHOSTTY_REF}/src/renderer/shaders/shadertoy_prefix.glsl"

here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 3 "$PREFIX_URL" -o "$tmp/prefix.glsl"
cat "$tmp/prefix.glsl" "$here/shaders/window-tint-border.glsl" > "$tmp/shader.frag"
glslangValidator -G "$tmp/shader.frag" -o /dev/null
echo "shader OK (ghostty ${GHOSTTY_REF})"
