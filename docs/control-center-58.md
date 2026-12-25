# Control Center 0.10.58

The reference is 22F76. The test system is a 23G90 phone VM at 393 × 852 pt, 3×. No system assets are packaged.

## Findings

- The MediaControlsModuleSessionView metadata slots +0x228 and +0x2a0 resolved to 0x1a3b0fd28 and 0x1a3b10918. The former participates in the Swift background setter path. The full-page session had systemBackgroundColor, glass and no MTMaterialView. The expanded session kept a 30.2 pt material under a 40 pt host. Restrict color interception to Control Center sessions and synchronize a single factory material when layout changes.
- The phone factory now uses modules (4). CoreMaterial receives blur radius 30 and zoom 0.05 only for the matching modulesBackground pair. Secondary surfaces use the tertiary factory. FocusUI calls _UISolariumEnabled through the stub at 0x2562075c0. On this guest the visible focus rows already contained MTMaterialView with 37 pt corners and the add control used 24 pt. Preserve that path.
- CCUISliderExpandedModuleContinuousCornerRadius supplies the expanded geometry. The 140 × 370 pt brightness container, track and material measured 40 pt after the change. The button reads its tinted flag directly before updating the highlight. Resolve that flag by name and type.
- Connectivity templates could have two visible module materials with different radii. Prefer the existing native surface. The gallery glass belongs to a wrapper above CCUIControlHostView. CCUIAccessoryButton is shared between the header and edit footer. Keep the footer material outside foreground compositing when returning from the gallery.

## Validation

On the same multicolored textured wallpaper, inspect favorites before editing, media, connectivity, expanded media, AirPlay, expanded connectivity, Focus, timer, both sliders, edit, gallery, gallery dismissal and repeat appearance changes. Sample eight rapid page selections per appearance. Check the desktop, lock screen player and notifications on exit. The test used a loaded paused Test Track and local speaker. Remote streaming, physical phones, other screen sizes and frame-perfect equivalence remain unverified.
