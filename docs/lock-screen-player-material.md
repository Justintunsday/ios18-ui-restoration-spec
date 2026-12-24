# Lock screen player material comparison

The 22F76 and 23G90 MaterialKit implementations both select a CoreMaterial name from the integer recipe and the material view's compatible trait collection. The display appearance alone does not identify the active recipe.

| Build | Numeric recipe resolver | Jump table | Recipe 1 | Recipe 22 |
|---|---|---|---|---|
| 22F76 | 0x2155b6cf8 | 0x2155b6ed4 | 0x2155b6d38 | 0x2155b6e68 |
| 23G90 | 0x223a1c53c | 0x223a1c71c | 0x223a1c57c | 0x223a1c6ac |

The resolver selects plattersDark for recipe 1 when the style equals 2 and platters otherwise. Recipe 22 resolves to tintablePlatters. The paired CoreMaterial files compared equal after plist decoding, including platterFillLight, platterFillDark, platterStrokeLight and platterStrokeDark.

| Name | Blur radius | Backdrop scale | Saturation | Luminance amount |
|---|---:|---:|---:|---:|
| platters | 30 | 0.25 | 2.4 | 0.6 |
| plattersDark | 30 | 0.25 | 1.4 | 0.4 |
| tintablePlatters | 30 | 0.25 | 1.8 | unspecified |

## Host selection

On 22F76, CSActivityManager chooses recipe 22 for a non-null resolved tint and recipe 1 otherwise at 0x1d8719bc0. NCNotificationListSupplementaryHostingView inserts a separate tint view inside the custom content at 0x1d7e92a94 when needed. The equivalent 23G90 tint setter calls setGlassTintColor: at 0x223c55200. NCPlatterView defaults to supportsGlass at 0x223cf0f8c.

A test using recipe 1 on a MediaRemoteUI host checks the untinted branch. The numeric mapping and plist comparisons alone cannot establish which branch a running 22F76 player uses. For visual comparisons, hold the wallpaper and artwork fixed and record both the screen and platter appearance. Check that the material is removed and the original state restored when the host is reused.
