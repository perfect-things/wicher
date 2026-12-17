# GlassLab

A standalone playground for Liquid Glass and blur settings — not part of Wicher (no shared
code, its own build). One resizable, see-through panel over whatever is behind it, built
from three layers, bottom to top:

1. **Blur** — a tunable backdrop blur (private `CABackdropLayer` + `CAFilter`: radius,
   saturation, brightness), or an `NSVisualEffectView` material, or none.
2. **Tint** — a color at an opacity.
3. **Glass** — `NSGlassEffectView`: Regular, Clear, or one of its hidden variants
   (`_variant`), plus its hidden subdued / scrim / adaptive / content-lensing states and tint.

The ⚙︎ button in the top-right corner opens the controls; **Copy settings** puts them on the
clipboard. Drag the panel to move the window; resize it from its edges.

It starts at the closest match found for the native ⌘Tab plate: hidden variant 15 (clear,
with the rim) over a radius-5 backdrop blur and a light dark tint.

```sh
prototypes/GlassLab/build.sh
open prototypes/GlassLab/GlassLab.app
```
