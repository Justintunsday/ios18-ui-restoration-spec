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

## 0.10.47 observations on the 23G90 vPhone test copy

With the same Test Track and wallpaper pair, both new media hosts reported materialRecipe 1, nil glassTintColor and supportsGlass enabled before intervention. The light host and screen both reported style 1 and the new MTMaterialView resolved to platters. The dark host and screen reported style 2 and the material resolved to plattersDark. This build adds a native material view inside the media content and disables glass for that platter. The material is created with recipe 1 and does not reproduce custom tinted activities.

SpringBoard PID 21826 remained running through both switches. Music PID 21918 hit a 10 second background scene-update watchdog during the light to dark transition. Dark appearance was tested after reopening Music. On the return to light, Music PID 22055 survived and the card updated. Playback progress remained at zero. These observations cover the CoverSheet player through Notification Center. They do not establish uninterrupted audio, a locked-device test, or pixel equivalence to a running 22F76 device.
