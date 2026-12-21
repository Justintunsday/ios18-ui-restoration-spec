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
