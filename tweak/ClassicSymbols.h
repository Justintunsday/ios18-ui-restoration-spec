// ClassicSymbols.h
// System Functional Icons & SF Symbols iOS 18.5 (22F76) restoration hooks
// Preserves per-surface UIImageSymbolConfiguration weight/scale hierarchy
// (NEVER globally forces uniform SF Symbol weight).

#ifndef CLASSIC_SYMBOLS_H
#define CLASSIC_SYMBOLS_H

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

// Clean-room iOS 18.5 functional icon & symbol restoration notes:
// - Settings colored menu icons: restored natively via IconFoundation IFDefaults /
//   IFSymbol (_useIconStack = NO) + CoreUI CUIVectorGlyphGraphicVariantOptions (0.225).
// - In-app nav bar back arrow, toolbars, Tab Bar, share/favorite/delete/edit/search/clear/close:
//   restored via UIDesignRequiresCompatibility + Solarium feature-flag suppression +
//   disabling 23G90 _UIButtonBarButtonVisualProviderIOS monochromatic glass treatment.
// - Notification Center glyph controls (Clear / X / options):
//   restored via NCGlyphControl _configureGlassForPresentedView suppression.
// - Context menu & system alert icons:
//   restored via _UIContextMenuPlatformMetrics classic blur & non-glass presentation.
// - Lock Screen Flashlight & Camera quick actions:
//   restored via CoverSheet 50pt diameter + exact 22F76 3x contour scaling (0.944 / 0.897).
// - Status Bar battery/signal/network & Control Center icons:
//   verified 22F76 vs 23G90 method parity; CC punch-out vibrancy & materials preserved.
// - CoreGlyphs battery.100percent / battery.50percent container_recipes optical offset
//   (22F76 y_offset 0.014 -> 23G90 0.003105) restored when rendering encapsulated variants.

@protocol IOS18GraphicSymbolDescProto <NSObject>
@optional
- (NSString *)name;
@end

static __attribute__((unused)) BOOL IOS18IsBatteryContainerSymbolName(NSString *name) {
    return [name isEqualToString:@"battery.100percent"] ||
           [name isEqualToString:@"battery.50percent"];
}

#endif /* CLASSIC_SYMBOLS_H */
