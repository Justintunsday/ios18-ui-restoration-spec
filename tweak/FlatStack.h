// FlatStack.h
// Recursive flat (no-lighting, no-specular, no-shadow) CoreUI icon layer stack renderer
// Objective-C ARC compatible

#ifndef FLAT_STACK_H
#define FLAT_STACK_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

@protocol FlatStackCatalog <NSObject>
@optional
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
- (id)iconLayerStackWithName:(NSString *)name
                 scaleFactor:(double)factor
                 deviceIdiom:(long long)idiom
               deviceSubtype:(unsigned long long)subtype
                displayGamut:(unsigned long long)gamut
              appearanceName:(NSString *)appearance
                      locale:(id)locale;
- (id)colorWithName:(NSString *)name
       displayGamut:(long long)gamut
        deviceIdiom:(long long)idiom
     appearanceName:(NSString *)appearance;
- (id)colorWithName:(NSString *)name
       displayGamut:(long long)gamut;
@end

@protocol FlatStackNode <NSObject>
@optional
- (NSArray *)layers;
- (CGSize)size;
- (double)scale;
- (CGRect)frame;
- (double)opacity;
- (int)blendMode;
- (CGImageRef)image;
- (BOOL)isVectorBased;
- (CGImageRef)createImageFromPDFRenditionWithScale:(double)scale CF_RETURNS_RETAINED;
- (CGImageRef)rasterizeImageUsingScaleFactor:(double)factor forTargetSize:(CGSize)size CF_RETURNS_RETAINED;
- (CGColorRef)color;
- (CGColorRef)cgColor;
- (id)gradient;
- (NSString *)gradientOrColorName;
- (id)_rendition;
@end


@protocol FlatStackGradient <NSObject>
- (NSArray *)colors;
- (NSArray *)colorStops;
- (CGPoint)gradientStartPoint;
- (CGPoint)gradientEndPoint;
- (long long)gradientType;
@end
static CGColorSpaceRef FlatStackCreateTargetColorSpace(void) {
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    if (!cs) {
        cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    }
    if (!cs) {
        cs = CGColorSpaceCreateDeviceRGB();
    }
    return cs;
}

static CGColorRef FlatStackExtractCGColor(id obj) {
    if (!obj) return NULL;
    if (CFGetTypeID((__bridge CFTypeRef)obj) == CGColorGetTypeID()) {
        return (__bridge CGColorRef)obj;
    }
    if ([obj isKindOfClass:[UIColor class]]) {
        return [(UIColor *)obj CGColor];
    }
    id<FlatStackNode> colorLike = (id<FlatStackNode>)obj;
    if ([colorLike respondsToSelector:@selector(cgColor)]) {
        CGColorRef c = [colorLike cgColor];
        if (c) return c;
    }
    if ([colorLike respondsToSelector:@selector(color)]) {
        CGColorRef c = [colorLike color];
        if (c) return c;
    }
    return NULL;
}

static void FlatStackDrawCGGradientInRect(CGContextRef ctx,
                                          CGGradientRef cgGrad,
                                          CGPoint startNorm,
                                          CGPoint endNorm,
                                          BOOL isRadial,
                                          CGRect rect) {
    if (!cgGrad || CGRectIsEmpty(rect)) return;
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, rect);
    CGGradientDrawingOptions opts = kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation;
    if (isRadial) {
        CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
        CGFloat radius = (CGFloat)(0.5 * hypot(CGRectGetWidth(rect), CGRectGetHeight(rect)));
        CGContextDrawRadialGradient(ctx, cgGrad, center, 0.0, center, radius, opts);
    } else {
        CGPoint p0 = CGPointMake(CGRectGetMinX(rect) + startNorm.x * CGRectGetWidth(rect),
                                 CGRectGetMinY(rect) + startNorm.y * CGRectGetHeight(rect));
        CGPoint p1 = CGPointMake(CGRectGetMinX(rect) + endNorm.x * CGRectGetWidth(rect),
                                 CGRectGetMinY(rect) + endNorm.y * CGRectGetHeight(rect));
        CGContextDrawLinearGradient(ctx, cgGrad, p0, p1, opts);
    }
    CGContextRestoreGState(ctx);
}


static BOOL FlatStackDrawGradientObject(CGContextRef ctx,id<FlatStackGradient> grad,CGRect rect) {
    if (![grad respondsToSelector:@selector(gradientStartPoint)]) return NO;
    NSArray *colors=[grad colors], *stops=[grad colorStops];
    NSUInteger n=colors.count;
    IOS18AppendLog([NSString stringWithFormat:@"StackGradient %@ %@ %ld",colors,stops,(long)[grad gradientType]]);
    if(n<2 || n>256) return NO;
    CGFloat loc[256];
    NSMutableArray *resolved=[NSMutableArray array];
    for(NSUInteger i=0;i<n;i++){
        CGColorRef c=FlatStackExtractCGColor(colors[i]);
        if(!c) return NO;
        [resolved addObject:(__bridge id)c];
        loc[i]=stops.count==n ? [stops[i] doubleValue] : (CGFloat)i/(n-1);
        if(!isfinite(loc[i]) || loc[i]<0 || loc[i]>1 || (i && loc[i]<loc[i-1])) return NO;
    }
    CGGradientRef g=CGGradientCreateWithColors(CGBitmapContextGetColorSpace(ctx),(__bridge CFArrayRef)resolved,loc);
    if(!g) return NO;
    FlatStackDrawCGGradientInRect(ctx,g,[grad gradientStartPoint],[grad gradientEndPoint],[grad gradientType]==1,rect);
    CGGradientRelease(g);
    return YES;
}
static BOOL FlatStackDrawFill(CGContextRef ctx, CGColorRef color, id gradObj, CGRect rect) {
    if (CGRectIsEmpty(rect)) return NO;
    if (gradObj && FlatStackDrawGradientObject(ctx, gradObj, rect)) {
        return YES;
    }
    if (color) {
        CGContextSetFillColorWithColor(ctx, color);
        CGContextFillRect(ctx, rect);
        return YES;
    }
    return NO;
}

static void FlatStackDrawImageInFlippedRect(CGContextRef ctx, CGRect frame, CGImageRef image) {
    if (!image || CGRectIsEmpty(frame)) return;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, frame.origin.x, frame.origin.y + frame.size.height);
    CGContextScaleCTM(ctx, 1.0, -1.0);
    CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, frame.size.width, frame.size.height), image);
    CGContextRestoreGState(ctx);
}

static CGImageRef FlatStackCreateAlphaMaskAndBounds(CGImageRef image,
                                                    CGRect frame,
                                                    CGRect *outContentRect) {
    if (!image) return NULL;
    size_t srcW = CGImageGetWidth(image);
    size_t srcH = CGImageGetHeight(image);
    if (srcW == 0 || srcH == 0) return NULL;

    size_t mw = srcW;
    size_t mh = srcH;
    const size_t kMaxMaskDim = 1024;
    if (mw > kMaxMaskDim || mh > kMaxMaskDim) {
        double scale = (double)kMaxMaskDim / (double)(mw > mh ? mw : mh);
        mw = (size_t)llround((double)mw * scale);
        mh = (size_t)llround((double)mh * scale);
        if (mw == 0) mw = 1;
        if (mh == 0) mh = 1;
    }

    CGColorSpaceRef rgbSpace = CGColorSpaceCreateDeviceRGB();
    size_t bpr = mw * 4;
    CGContextRef tmpCtx = CGBitmapContextCreate(
        NULL, mw, mh, 8, bpr, rgbSpace,
        (CGBitmapInfo)(kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big));
    CGColorSpaceRelease(rgbSpace);
    if (!tmpCtx) return NULL;

    CGContextSetInterpolationQuality(tmpCtx, kCGInterpolationHigh);
    CGContextDrawImage(tmpCtx, CGRectMake(0.0, 0.0, (CGFloat)mw, (CGFloat)mh), image);

    const uint8_t *rgba = (const uint8_t *)CGBitmapContextGetData(tmpCtx);
    size_t actualBpr = CGBitmapContextGetBytesPerRow(tmpCtx);
    if (!rgba) {
        CGContextRelease(tmpCtx);
        return NULL;
    }

    uint8_t *grayBuf = (uint8_t *)malloc(mw * mh);
    if (!grayBuf) {
        CGContextRelease(tmpCtx);
        return NULL;
    }

    size_t minX = mw, minY = mh, maxX = 0, maxY = 0;
    BOOL hasAlpha = NO;
    for (size_t y = 0; y < mh; y++) {
        const uint8_t *srcRow = rgba + y * actualBpr;
        uint8_t *dstRow = grayBuf + y * mw;
        for (size_t x = 0; x < mw; x++) {
            uint8_t a = srcRow[x * 4 + 3];
            dstRow[x] = a;
            if (a > 0) {
                hasAlpha = YES;
                if (x < minX) minX = x;
                if (x > maxX) maxX = x;
                if (y < minY) minY = y;
                if (y > maxY) maxY = y;
            }
        }
    }
    CGContextRelease(tmpCtx);

    if (!hasAlpha) {
        free(grayBuf);
        return NULL;
    }

    if (outContentRect) {
        *outContentRect = CGRectMake(
            frame.origin.x + ((CGFloat)minX / (CGFloat)mw) * frame.size.width,
            frame.origin.y + ((CGFloat)minY / (CGFloat)mh) * frame.size.height,
            ((CGFloat)(maxX - minX + 1) / (CGFloat)mw) * frame.size.width,
            ((CGFloat)(maxY - minY + 1) / (CGFloat)mh) * frame.size.height
        );
    }

    CFDataRef maskData = CFDataCreate(kCFAllocatorDefault, grayBuf, (CFIndex)(mw * mh));
    free(grayBuf);
    if (!maskData) return NULL;

    CGDataProviderRef provider = CGDataProviderCreateWithCFData(maskData);
    CFRelease(maskData);
    if (!provider) return NULL;

    CGColorSpaceRef graySpace = CGColorSpaceCreateDeviceGray();
    CGImageRef maskImg = CGImageCreate(
        mw, mh, 8, 8, mw, graySpace,
        (CGBitmapInfo)kCGImageAlphaNone,
        provider, NULL, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(graySpace);
    CGDataProviderRelease(provider);
    return maskImg;
}

static CGImageRef FlatStackCopyLayerImage(id<FlatStackNode> node,
                                          CGRect frame,
                                          double pxPerStackUnitX,
                                          double pxPerStackUnitY,
                                          double renderScale) {
    if (!node || frame.size.width*pxPerStackUnitX>4096 || frame.size.height*pxPerStackUnitY>4096) return NULL;

    // 1. Direct bitmap image (CUINamedLayerImage / CUINamedImage)
    if ([node respondsToSelector:@selector(image)]) {
        CGImageRef img = [node image];
        if (img) {
            return CGImageRetain(img);
        }
    }

    // 2. Vector SVG / PDF layer (CUINamedLayerVectorSVGImage / CUINamedVectorImage)
    if ([node respondsToSelector:@selector(rasterizeImageUsingScaleFactor:forTargetSize:)]) {
        CGSize pixelTarget = CGSizeMake(
            fmax(1.0, ceil(frame.size.width * pxPerStackUnitX)),
            fmax(1.0, ceil(frame.size.height * pxPerStackUnitY))
        );
        CGImageRef raster = [node rasterizeImageUsingScaleFactor:1.0 forTargetSize:pixelTarget];
        if (raster) return raster;

        if (frame.size.width > 0.0 && frame.size.height > 0.0) {
            raster = [node rasterizeImageUsingScaleFactor:fmax(1.0, renderScale)
                                            forTargetSize:frame.size];
            if (raster) return raster;
        }
    }

    // 3. PDF rendition fallback on CUINamedImage
    if ([node respondsToSelector:@selector(isVectorBased)] &&
        [node isVectorBased] &&
        [node respondsToSelector:@selector(createImageFromPDFRenditionWithScale:)]) {
        CGImageRef pdfImg = [node createImageFromPDFRenditionWithScale:fmax(1.0, renderScale)];
        if (pdfImg) return pdfImg;
    }

    return NULL;
}

static CGColorRef FlatStackCopyCatalogNamedColor(id<FlatStackCatalog> catalog,
                                                 NSString *colorName,
                                                 long long idiom,
                                                 NSString *appearanceName) {
    if (!catalog || colorName.length == 0) return NULL;
    id namedColor = nil;
    if ([catalog respondsToSelector:@selector(colorWithName:displayGamut:deviceIdiom:appearanceName:)]) {
        namedColor = [catalog colorWithName:colorName
                               displayGamut:1
                                deviceIdiom:idiom
                             appearanceName:appearanceName];
        if (!namedColor) {
            namedColor = [catalog colorWithName:colorName
                                   displayGamut:0
                                    deviceIdiom:idiom
                                 appearanceName:appearanceName];
        }
    }
    if (!namedColor && [catalog respondsToSelector:@selector(colorWithName:displayGamut:)]) {
        namedColor = [catalog colorWithName:colorName displayGamut:1];
        if (!namedColor) {
            namedColor = [catalog colorWithName:colorName displayGamut:0];
        }
    }
    CGColorRef c = FlatStackExtractCGColor(namedColor);
    return c ? CGColorRetain(c) : NULL;
}

static void FlatStackTrace(id object) {
    if (!object) return;
    static NSMutableSet *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen=[NSMutableSet set]; });
    Class cls=[object class];
    @synchronized(seen) {
        if ([seen containsObject:cls]) return;
        [seen addObject:cls];
    }
    NSMutableString *msg=[NSMutableString stringWithFormat:@"StackClass %@",cls];
    unsigned n=0;
    Method *methods=class_copyMethodList(cls,&n);
    for(unsigned i=0;i<n;i++){
        NSString *key=NSStringFromSelector(method_getName(methods[i]));
        if ([key.lowercaseString containsString:@"layer"] || [key.lowercaseString containsString:@"icon"] ||
            (n<100 && ![key containsString:@":"]))
            [msg appendFormat:@" %@=%s",key,method_getTypeEncoding(methods[i])];
    }
    free(methods);
    IOS18AppendLog(msg);
}

static BOOL FlatStackDrawNode(CGContextRef ctx,
                              id rawNode,
                              id<FlatStackCatalog> catalog,
                              CGSize stackSize,
                              double pxPerStackUnitX,
                              double pxPerStackUnitY,
                              double renderScale,
                              long long idiom,
                              NSString *appearanceName) {
    if (!rawNode) return NO;
    FlatStackTrace(rawNode);
    id<FlatStackNode> node = (id<FlatStackNode>)rawNode;

    // Opacity & blend mode (all Liquid Glass lighting/specular/shadow/translucency flags ignored)
    double opacity = 1.0;
    if ([node respondsToSelector:@selector(opacity)]) {
        const char *encoding = [rawNode methodSignatureForSelector:@selector(opacity)].methodReturnType;
        if (encoding && encoding[0]=='f') {
            float (*readOpacity)(id, SEL) = (float (*)(id, SEL))[rawNode methodForSelector:@selector(opacity)];
            opacity = readOpacity(rawNode,@selector(opacity));
        } else if (encoding && encoding[0]=='d') {
            opacity = [node opacity];
        } else return NO;
    }
    IOS18AppendLog([NSString stringWithFormat:@"StackNode %@ opacity=%.4g", [rawNode class],opacity]);
    if (!isfinite(opacity)) return NO;
    if (opacity <= 0.0001) return opacity == 0;
    if (opacity > 1.0) opacity = 1.0;

    CGBlendMode blendMode = kCGBlendModeNormal;
    if ([node respondsToSelector:@selector(blendMode)]) {
        int rawBlend = [node blendMode];
        if (rawBlend >= kCGBlendModeNormal && rawBlend <= kCGBlendModePlusLighter) {
            blendMode = (CGBlendMode)rawBlend;
        }
    }

    // Group node: composite children inside a transparency layer without lighting/shadow effects
    if ([node respondsToSelector:@selector(layers)]) {
        NSArray *children = [node layers];
        if (children.count > 0) {
            CGContextSaveGState(ctx);
            CGContextSetAlpha(ctx, (CGFloat)opacity);
            CGContextSetBlendMode(ctx, blendMode);
            CGContextBeginTransparencyLayer(ctx, NULL);

            BOOL drewChild = NO;
            for (id child in children) {
                if (FlatStackDrawNode(ctx, child, catalog, stackSize,
                                      pxPerStackUnitX, pxPerStackUnitY,
                                      renderScale, idiom, appearanceName)) {
                    drewChild = YES;
                } else { drewChild = NO; break; }
            }

            CGContextEndTransparencyLayer(ctx);
            CGContextRestoreGState(ctx);
            return drewChild;
        }
    }

    // Leaf node frame (top-left origin in stack coordinate space)
    CGRect frame = CGRectMake(0.0, 0.0, stackSize.width, stackSize.height);
    if ([node respondsToSelector:@selector(frame)]) {
        CGRect f = [node frame];
        if (isfinite(f.origin.x) && isfinite(f.origin.y) &&
            isfinite(f.size.width) && isfinite(f.size.height) &&
            f.size.width > 0.0 && f.size.height > 0.0) {
            frame = f;
        }
    }

    // Resolve optional fill (color / gradient)
    CGColorRef fillColor = NULL;
    CGColorRef retainedFallbackColor = NULL;
    id fillGradient = nil;
    // CoreUI exposes standalone stack fills directly, without a wrapper.
    if ([node respondsToSelector:@selector(gradientStartPoint)]) {
        fillGradient = rawNode;
    } else if ([node respondsToSelector:@selector(gradient)]) {
        fillGradient = [node gradient];
    }
    if ([node respondsToSelector:@selector(cgColor)]) {
        fillColor = [node cgColor];
    } else if ([node respondsToSelector:@selector(color)]) {
        fillColor = [node color];
    }
    if (!fillGradient && !fillColor && [node respondsToSelector:@selector(gradientOrColorName)]) {
        NSString *fillName = [node gradientOrColorName];
        retainedFallbackColor = FlatStackCopyCatalogNamedColor(catalog, fillName, idiom, appearanceName);
        fillColor = retainedFallbackColor;
    }

    // Resolve optional bitmap / vector image
    CGImageRef layerImage = FlatStackCopyLayerImage(
        node, frame, pxPerStackUnitX, pxPerStackUnitY, renderScale);

    IOS18AppendLog([NSString stringWithFormat:@"StackLeaf %@ %@ image=%d color=%d gradient=%d",[rawNode class],NSStringFromCGRect(frame),!!layerImage,!!fillColor,!!fillGradient]);
    BOOL drew = NO;

    if (layerImage && (fillColor || fillGradient)) {
        // Masked fill element (mirrors FlatGlass _drawElement with fill)
        CGRect contentRect = frame;
        CGImageRef maskImg = FlatStackCreateAlphaMaskAndBounds(layerImage, frame, &contentRect);
        if (maskImg) {
            CGContextSaveGState(ctx);
            CGContextSetAlpha(ctx, (CGFloat)opacity);
            CGContextSetBlendMode(ctx, blendMode);
            CGContextBeginTransparencyLayer(ctx, NULL);

            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, frame.origin.x, frame.origin.y + frame.size.height);
            CGContextScaleCTM(ctx, 1.0, -1.0);
            CGContextClipToMask(ctx, CGRectMake(0.0, 0.0, frame.size.width, frame.size.height), maskImg);
            CGContextScaleCTM(ctx, 1.0, -1.0);
            CGContextTranslateCTM(ctx, -frame.origin.x, -(frame.origin.y + frame.size.height));
            drew = FlatStackDrawFill(ctx, fillColor, fillGradient, contentRect);
            CGContextRestoreGState(ctx);

            CGContextEndTransparencyLayer(ctx);
            CGContextRestoreGState(ctx);
            CGImageRelease(maskImg);
        }
    } else if (layerImage) {
        // Full-color bitmap or vector artwork
        CGContextSaveGState(ctx);
        CGContextSetAlpha(ctx, (CGFloat)opacity);
        CGContextSetBlendMode(ctx, blendMode);
        FlatStackDrawImageInFlippedRect(ctx, frame, layerImage);
        CGContextRestoreGState(ctx);
        drew = YES;
    } else if (fillColor || fillGradient) {
        // Pure solid/gradient fill layer (e.g., background layer)
        CGContextSaveGState(ctx);
        CGContextSetAlpha(ctx, (CGFloat)opacity);
        CGContextSetBlendMode(ctx, blendMode);
        drew = FlatStackDrawFill(ctx, fillColor, fillGradient, frame);
        CGContextRestoreGState(ctx);
    }

    if (layerImage) CGImageRelease(layerImage);
    if (retainedFallbackColor) CGColorRelease(retainedFallbackColor);
    return drew;
}

static BOOL FlatStackContextHasVisiblePixels(CGContextRef ctx) {
    const uint8_t *data = (const uint8_t *)CGBitmapContextGetData(ctx);
    if (!data) return NO;
    size_t w = CGBitmapContextGetWidth(ctx);
    size_t h = CGBitmapContextGetHeight(ctx);
    size_t bpr = CGBitmapContextGetBytesPerRow(ctx);
    for (size_t y = 0; y < h; y++) {
        const uint8_t *row = data + y * bpr;
        for (size_t x = 0; x < w; x++) {
            if (row[x * 4 + 3] > 0) return YES;
        }
    }
    return NO;
}

static UIImage *IOS18RenderFlatStack(NSURL *bundle, NSString *name, BOOL dark) {
    if (!bundle || name.length == 0) return nil;

    UIImage *result = nil;
    @autoreleasepool {
        NSURL *carURL = bundle;
        if ([bundle.pathExtension caseInsensitiveCompare:@"car"] != NSOrderedSame) {
            carURL = [bundle URLByAppendingPathComponent:@"Assets.car"];
        }
        if (!carURL.isFileURL || ![[NSFileManager defaultManager] fileExistsAtPath:carURL.path]) {
            return nil;
        }

        Class catalogClass = NSClassFromString(@"CUICatalog");
        if (!catalogClass) return nil;

        NSError *error = nil;
        id<FlatStackCatalog> catalog = [(id<FlatStackCatalog>)[catalogClass alloc] initWithURL:carURL error:&error];
        FlatStackTrace(catalog);
        if (!catalog || ![catalog respondsToSelector:@selector(iconLayerStackWithName:scaleFactor:deviceIdiom:deviceSubtype:displayGamut:appearanceName:locale:)]) {
            return nil;
        }

        CGFloat screenScale = 3.0;
        if (screenScale < 1.0) screenScale = 3.0;
        long long primaryIdiom = ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad) ? 2 : 1;

        NSArray *appearances = dark
            ? @[ @"UIAppearanceDark", [NSNull null] ]
            : @[ @"UIAppearanceLight", [NSNull null] ];
        long long idioms[2] = { primaryIdiom, 0 };
        unsigned long long gamuts[2] = { 1 /* P3 */, 0 /* sRGB */ };
        double scales[4] = { (double)screenScale, 3.0, 2.0, 1.0 };

        id<FlatStackNode> stack = nil;
        NSString *matchedAppearance = dark ? @"UIAppearanceDark" : @"UIAppearanceLight";
        long long matchedIdiom = primaryIdiom;

        for (NSString *asset in @[name,[name stringByAppendingString:@".iconstack"]]) {
        for (id appObj in appearances) {
            NSString *appName = (appObj == [NSNull null]) ? nil : (NSString *)appObj;
            for (int g = 0; g < 2 && !stack; g++) {
                for (int idm = 0; idm < 2 && !stack; idm++) {
                    for (int s = 0; s < 4 && !stack; s++) {
                        if (s > 0 && fabs(scales[s] - scales[0]) < 0.01) continue;
                        id candidate = [catalog iconLayerStackWithName:asset
                                                           scaleFactor:scales[s]
                                                           deviceIdiom:idioms[idm]
                                                         deviceSubtype:0
                                                          displayGamut:gamuts[g]
                                                        appearanceName:appName
                                                                locale:nil];
                        FlatStackTrace(candidate);
                        if (candidate && [candidate respondsToSelector:@selector(layers)]) {
                            NSArray *layers = [(id<FlatStackNode>)candidate layers];
                            if (layers.count > 0) {
                                stack = (id<FlatStackNode>)candidate;
                                matchedAppearance = appName ?: (dark ? @"UIAppearanceDark" : @"UIAppearanceLight");
                                matchedIdiom = idioms[idm];
                            }
                        }
                    }
                }
            }
            if (stack) break;
        }

            if (stack) break;
        }
        if (!stack) return nil;
        IOS18AppendLog([NSString stringWithFormat:@"StackFound %@ %@ count=%lu",bundle.lastPathComponent,matchedAppearance,(unsigned long)[stack layers].count]);

        CGSize stackSize = [stack respondsToSelector:@selector(size)] ? [stack size] : CGSizeZero;
        if (!isfinite(stackSize.width) || !isfinite(stackSize.height) ||
            stackSize.width <= 0.0 || stackSize.height <= 0.0) {
            return nil;
        }

        double stackScale = ([stack respondsToSelector:@selector(scale)] && [stack scale] > 0.0)
            ? [stack scale] : 1.0;
        double effectiveScale = stackScale;
        if (stackSize.width * effectiveScale < 180.0 && (double)screenScale > effectiveScale) {
            effectiveScale = (double)screenScale;
        }
        double maxDim = fmax(stackSize.width * effectiveScale, stackSize.height * effectiveScale);
        if (maxDim > 1024.0) {
            effectiveScale *= (1024.0 / maxDim);
        }

        size_t pxW = (size_t)llround(stackSize.width * effectiveScale);
        size_t pxH = (size_t)llround(stackSize.height * effectiveScale);
        if (pxW == 0 || pxH == 0) return nil;

        CGColorSpaceRef colorSpace = FlatStackCreateTargetColorSpace();
        if (!colorSpace) return nil;

        CGContextRef ctx = CGBitmapContextCreate(
            NULL, pxW, pxH, 8, pxW * 4, colorSpace,
            (CGBitmapInfo)(kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big));
        CGColorSpaceRelease(colorSpace);
        if (!ctx) return nil;

        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);

        // Top-left-origin stack coordinate CTM (matches FlatGlass 0x63f0-0x6474)
        double sx = (double)pxW / stackSize.width;
        double sy = (double)pxH / stackSize.height;
        CGAffineTransform ctm = CGAffineTransformScale(
            CGAffineTransformMakeTranslation(0.0, (CGFloat)pxH),
            (CGFloat)sx, (CGFloat)(-sy));
        CGContextConcatCTM(ctx, ctm);

        BOOL drewAny = NO;
        for (id child in [stack layers]) {
            if (FlatStackDrawNode(ctx, child, catalog, stackSize,
                                  sx, sy, effectiveScale,
                                  matchedIdiom, matchedAppearance)) {
                drewAny = YES;
            } else { drewAny = NO; break; }
        }

        if (drewAny && FlatStackContextHasVisiblePixels(ctx)) {
            CGImageRef outImg = CGBitmapContextCreateImage(ctx);
            if (outImg) {
                result = [UIImage imageWithCGImage:outImg
                                             scale:(CGFloat)effectiveScale
                                       orientation:UIImageOrientationUp];
                CGImageRelease(outImg);
            }
        }
        CGContextRelease(ctx);
    }
    return result;
}

#endif /* FLAT_STACK_H */
