// Ghostty Window Tint: project-colored border
//
// Draws a thin border around each terminal pane in the current project's color.
// The project color is set by ghostty-window-tint.zsh, which sets the cursor color
// (OSC 12) on every prompt. Ghostty gives that to this shader as iCursorColor.
//
// If the cursor color is gray or unset (no project tint), no border is drawn.

// Border thickness in physical pixels (on a Retina display, 6.0 is 3 points).
const float BORDER_PX = 6.0;

// How far the border fades toward the background when the pane is not focused.
// 0.0 = no fade, 1.0 = border disappears.
const float UNFOCUSED_FADE = 0.6;

// Colors with less saturation than this are treated as "no tint".
const float MIN_CHROMA = 0.2;

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec4 term = texture(iChannel0, uv);

    vec3 accent = iCursorColor;
    float hi = max(accent.r, max(accent.g, accent.b));
    float lo = min(accent.r, min(accent.g, accent.b));
    float enabled = step(MIN_CHROMA, hi - lo);

    // Distance from this pixel to the nearest edge of the pane.
    float d = min(
        min(fragCoord.x, fragCoord.y),
        min(iResolution.x - fragCoord.x, iResolution.y - fragCoord.y)
    );
    float edge = 1.0 - smoothstep(BORDER_PX - 1.0, BORDER_PX, d);

    vec3 color = accent;
    if (iFocus == 0) {
        color = mix(accent, iBackgroundColor, UNFOCUSED_FADE);
    }

    fragColor = vec4(mix(term.rgb, color, edge * enabled), term.a);
}
