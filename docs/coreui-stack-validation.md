# CoreUI icon stack validation on 23G90

Use `python tools/icon_stack_audit.py path/to/*.ipa` with expanded file arguments.
The audit follows the main bundle Info.plist into Assets.car, then reads the BOM
KEYFORMAT, APPEARANCEKEYS and RENDITIONS trees. A primary stack must have CSI
layout 0x3fb, match CFBundleIconName plus .iconstack and contain a layer
reference list (1012). Counts below are immediate children, not leaf counts.

| Release | Primary | Light / dark | Content |
| --- | --- | --- | --- |
| [Feather](https://github.com/claration/feather/releases/tag/v2.10.1) | AppIcon | 2 / 2 | gradient and two bitmap layers in one group, opacities 0.14 and 1 |
| [Aidoku](https://github.com/Aidoku/Aidoku/releases/tag/v0.9.1) | AppIcon | 2 / 2 | white SVG, frame (209,206,605,612), named fill in dark mode |
| [Inferno](https://github.com/MakrSas/Inferno-iOS/releases/tag/v0.3.1) | Inferno | 3 / 3 | two groups, SVG stroke and gradient, named fill |
| [ompanion](https://github.com/edde746/ompanion/releases/tag/2.3.3) | ompanion | 2 / 2 | SVG with embedded gradient |

FlatGlassIconServices 1.8.4 uses its own rendition index and layer reference
resolver. In the examined slice, _drawNode resolves a key list at 0x6694,
uses the inherited rect when the reference has no positive size, and branches
on 0x3fc (group), 0x3fd (gradient) and 0x3f1 (color) at 0x66fc-0x6710.
Group opacity and blend precede recursion. _drawElement tests for a fill
at 0x8d14 before drawing contents. Its float opacity belongs to its own
record type and does not establish the ABI of CoreUI objects.

The tweak instead asks CUICatalog to resolve the tree. The 0.10.22 probe saw
the same counts in both appearances, but failed on the first standalone
CUINamedColor or CUINamedGradient. Stack lookup alone is not a render pass.
Check for FlatStack success for both dark=0 and dark=1 and inspect the
home-screen glyphs after a fresh SpringBoard load. A successful background
with a missing foreground is a failure. Do not install PNG overrides for these tests.

## 0.10.25 result

Run 50816401803 (eb4506d) passed the packaged arm64e subtype check.
SpringBoard PID 1928 logged FlatStack success for all four bundles in both
appearances. No matching override PNGs were installed. Feather, Aidoku and
Inferno produced background samples 43, 38, 34, 30, 26 down the left side in
dark mode. The earlier radial interpretation of gradient type 1 gave a
center peak. ompanion retained its authored black fill. This validates the
tested stacks only. Precomposited JPEGs can still contain baked shading.

On the 393 by 852 pt display the measured outer radius was 55 pt and both
side and bottom insets were 12 pt. The Dock used a continuous 43 pt radius.
App icons in both locations continue using the incoming size times 0.2237.

## 0.10.26 contour check

Run 50818823478 (a81a167) passed the arm64e ABI check. SpringBoard PID
2660 used the fitted continuous path on 23G90. The ordinary icon clip and
clock share this helper. Phone in the Dock and Aidoku on the Home Screen
had less than one pixel of horizontal edge difference at 11 sampled rows
of their upper left corners in each appearance, after aligning the straight
edges. The previous version also passed this comparison. This does not
establish an exact match to a physical 22F76 device. All four third-party
stacks rendered in both appearances. Dock insets and radius were unchanged.
