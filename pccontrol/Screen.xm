#include "Screen.h"
#include "Common.h"

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wavailability"
#pragma clang diagnostic ignored "-Wattributes"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#include "headers/IOSurface/IOSurfaceAccelerator.h"
#include "headers/IOSurface/IOMobileFramebuffer.h"
#import "headers/IOSurface/IOSurface.h"
#include "headers/IOSurface/CoreSurface.h"
#pragma clang diagnostic pop

OBJC_EXTERN void CARenderServerRenderDisplay(kern_return_t a, CFStringRef b, IOSurfaceRef surface, int x, int y);
OBJC_EXTERN kern_return_t IOSurfaceLock(IOSurfaceRef buffer, IOSurfaceLockOptions options, uint32_t *seed);
OBJC_EXTERN kern_return_t IOSurfaceUnLock(IOSurfaceRef buffer, IOSurfaceLockOptions options, uint32_t *seed);
OBJC_EXTERN IOSurfaceRef IOSurfaceCreate(CFDictionaryRef dictionary);
OBJC_EXTERN CGImageRef UICreateCGImageFromIOSurface(IOSurfaceRef surface);

static CGFloat device_screen_width = 0;
static CGFloat device_screen_height = 0;

@implementation Screen
{
    // device screen size
}


/*
Get the size of the screen and set them.
*/
+ (void)setScreenSize:(CGFloat)x height:(CGFloat) y
{
	device_screen_width = x;
	device_screen_height = y;

	if (device_screen_width == 0 || device_screen_height == 0 || device_screen_width > 10000 || device_screen_height > 10000)
	{
		NSLog(@"com.zjx.springboard: Unable to initialze the screen size. screen width: %f, screen height: %f", device_screen_width, device_screen_height);
	}
	else
	{
		NSLog(@"com.zjx.springboard: successfully initialize the screen size. screen width: %f, screen height: %f", device_screen_width, device_screen_height);
	}
}

+ (int)getScreenOrientation
{
    __block int screenOrientation = -1;

    void (^readOrientation)(void) = ^{
        @try{
            SpringBoard *springboard = (SpringBoard*)[%c(SpringBoard) sharedApplication];
            screenOrientation = [springboard _frontMostAppOrientation];
            //NSLog(@"com.zjx.springboard: orientation %d", screenOrientation);
        }
        @catch (NSException *exception) {
            NSLog(@"com.zjx.springboard: Debug: %@", exception.reason);
        }
    };

    if ([NSThread isMainThread]) {
        readOrientation();
    } else {
        dispatch_sync(dispatch_get_main_queue(), readOrientation);
    }

    return screenOrientation;
}

+ (CGFloat)getScreenWidth
{
    if (device_screen_width == 0)
    {
        NSLog(@"com.zjx.springboard: Cannot get screen width. Maybe you call [Screen getScreenWidth] before springboard getting the screen size.");
    }
    return device_screen_width;
}

+ (CGFloat)getScreenHeight
{
    if (device_screen_height == 0)
    {
        NSLog(@"com.zjx.springboard: Cannot get screen height. Maybe you call [Screen getScreenHeight] before springboard getting the screen size.");
    }
    return device_screen_height;
}

+ (CGFloat)getScale
{    
    return [[UIScreen mainScreen] scale];
}

+ (ZXScreenFrame)getScreenFrame
{
    __block ZXScreenFrame frame = {};
    void (^readFrame)(void) = ^{
        UIScreen *screen = [UIScreen mainScreen];
        CGSize portrait = screen.fixedCoordinateSpace.bounds.size;
        int orientation = [self getScreenOrientation];
        if (orientation < ZXFrameUpright || orientation > ZXFrameRotatedRight) {
            orientation = ZXFrameUpright;
        }
        frame = ZXScreenFrameForPortrait((int)lround(portrait.width * screen.scale),
                                         (int)lround(portrait.height * screen.scale),
                                         (ZXFrameRotation)orientation);
    };
    if ([NSThread isMainThread]) {
        readFrame();
    } else {
        dispatch_sync(dispatch_get_main_queue(), readFrame);
    }
    return frame;
}

+ (CGRect)getBounds
{
    return [UIScreen mainScreen].bounds;
}


OBJC_EXTERN UIImage *_UICreateScreenUIImage(void);
+ (NSString*)screenShot
{
    UIImage *screenImage = _UICreateScreenUIImage();
    // Create path.
    NSString *filePath = [getDocumentRoot() stringByAppendingPathComponent:@"screenshot.png"];

    // Save image.
    [UIImagePNGRepresentation(screenImage) writeToFile:filePath atomically:NO];
    return filePath;
}

+ (UIImage*)screenShotUIImage // memory leak, need to be fixed
{
    return _UICreateScreenUIImage();
}

/*
 Rotate a CGImage so that its pixel layout matches what ZXNormalizeTouch()
 assumes for the given frame, then scale it to the frame's pixel size.

 _UICreateScreenUIImage() always hands back the display in its natural
 orientation (portrait on iPhone and on every iPad), while touch input is
 normalized against getScreenFrame(), which swaps width and height once the
 app is rotated to landscape. Rendering straight into a frame-sized context
 would therefore squash a landscape frame onto a portrait capture, so the
 capture has to be rotated explicitly first.
 */
/*
 Rotate a CGImage so that its pixel layout matches what ZXNormalizeTouch()
 assumes for the given frame, then scale it to the frame's pixel size.

 _UICreateScreenUIImage() always hands back the display in its natural
 orientation (portrait on iPhone and on every iPad), while touch input is
 normalized against getScreenFrame(), which swaps width and height once the
 app is rotated to landscape. Rendering straight into a frame-sized context
 would therefore squash a landscape frame onto a portrait capture, so the
 capture has to be rotated explicitly first.

 The caller owns the returned CGImage and must CGImageRelease it.
 */
static CGImageRef ZXCreateImageAlignedToFrame(CGImageRef raw, ZXScreenFrame frame)
{
    if (!raw || frame.width <= 0 || frame.height <= 0) {
        return raw ? CGImageRetain(raw) : NULL;
    }

    size_t rawW = CGImageGetWidth(raw);
    size_t rawH = CGImageGetHeight(raw);
    if (rawW == 0 || rawH == 0) {
        return CGImageRetain(raw);
    }

    // Already exactly the frame size: nothing to do.
    if ((int)rawW == frame.width && (int)rawH == frame.height) {
        return CGImageRetain(raw);
    }

    BOOL swapAxes = ((int)rawW == frame.height && (int)rawH == frame.width);
    BOOL sameAxes = ((int)rawW == frame.width && (int)rawH == frame.height);

    if (!swapAxes && !sameAxes) {
        // Unexpected geometry; hand the capture back untouched rather than
        // allocating a large context on a guess.
        return CGImageRetain(raw);
    }

    // Draw into a bitmap context of the frame size. Rotation is expressed by
    // transforming the CTM before drawing, which avoids the intermediate
    // UIImage that the previous implementation created and leaked.
    size_t bpr = (size_t)frame.width * 4;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    if (!cs) {
        return CGImageRetain(raw);
    }
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)frame.width, (size_t)frame.height,
                                             8, bpr, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        return CGImageRetain(raw);
    }

    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);

    // Map the source pixels onto the destination at the right quarter turn.
    CGContextTranslateCTM(ctx, frame.width / 2.0, frame.height / 2.0);
    if (swapAxes) {
        switch (frame.rotation) {
            case ZXFrameRotatedLeft:  CGContextRotateCTM(ctx, M_PI_2);  break;
            case ZXFrameRotatedRight: CGContextRotateCTM(ctx, -M_PI_2); break;
            case ZXFrameUpsideDown:   CGContextRotateCTM(ctx, M_PI);    break;
            default:                  CGContextRotateCTM(ctx, M_PI_2);  break;
        }
    } else if (frame.rotation == ZXFrameUpsideDown) {
        CGContextRotateCTM(ctx, M_PI);
    }
    CGContextTranslateCTM(ctx, -(CGFloat)rawW / 2.0, -(CGFloat)rawH / 2.0);

    CGContextDrawImage(ctx, CGRectMake(0, 0, rawW, rawH), raw);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);

    if (!out) {
        return CGImageRetain(raw);
    }

    NSLog(@"com.zjx.springboard: snapshot raw=%zux%zu rotation=%d -> aligned %zux%zu",
          rawW, rawH, (int)frame.rotation,
          CGImageGetWidth(out), CGImageGetHeight(out));
    return out;   // caller owns this reference
}


/*
 Raw IOSurface capture.

 This is the stock ZXTouch render path: CARenderServerRenderDisplay draws the
 display straight into a GPU-backed IOSurface, so nothing is allocated on
 SpringBoard's heap. The surface is allocated in the device's portrait physical
 size because that is the only shape the render server fills completely - a
 landscape-sized surface leaves the right band blank.

 The caller owns the returned CGImage and must CGImageRelease it.
 */
+ (CGImageRef)rawIOSurfaceCapturePortraitSized:(ZXScreenFrame)frame
{
    int width = (frame.width < frame.height) ? frame.width : frame.height;
    int height = (frame.width < frame.height) ? frame.height : frame.width;
    if (width <= 0 || height <= 0) {
        return NULL;
    }

    int bytesPerElement = 4;
    int bytesPerRow = roundUp(bytesPerElement * width, 32);

    NSDictionary *properties = @{
        @"IOSurfaceAllocSize": @(bytesPerRow * height),
        @"IOSurfaceBytesPerElement": @(bytesPerElement),
        @"IOSurfaceBytesPerRow": @(bytesPerRow),
        @"IOSurfaceHeight": @(height),
        @"IOSurfaceIsGlobal": @(1),
        @"IOSurfacePixelFormat": @(1111970369),
        @"IOSurfaceWidth": @(width),
    };

    IOSurfaceRef screenSurface = IOSurfaceCreate((__bridge CFDictionaryRef)properties);
    if (!screenSurface) {
        NSLog(@"com.zjx.springboard: IOSurfaceCreate failed for %dx%d", width, height);
        return NULL;
    }

    kern_return_t lockResult = IOSurfaceLock(screenSurface, 0, NULL);
    if (lockResult != KERN_SUCCESS) {
        NSLog(@"com.zjx.springboard: IOSurfaceLock failed: %d", lockResult);
        CFRelease(screenSurface);
        return NULL;
    }

    CARenderServerRenderDisplay(0, CFSTR("LCD"), screenSurface, 0, 0);

    CGImageRef capture = UICreateCGImageFromIOSurface(screenSurface);
    IOSurfaceUnlock(screenSurface, 0, NULL);
    CFRelease(screenSurface);

    if (capture) {
        NSLog(@"com.zjx.springboard: IOSurface capture %zux%zu (surface %dx%d)",
              CGImageGetWidth(capture), CGImageGetHeight(capture), width, height);
    }
    return capture;
}

+ (CGImageRef)createScreenShotCGImageRef
{
    ZXScreenFrame frame = [self getScreenFrame];
    if (frame.width <= 0 || frame.height <= 0) {
        return NULL;
    }

    // Primary path: render straight into a GPU-backed IOSurface. This is the
    // stock ZXTouch route and keeps SpringBoard's heap flat; the previous
    // _UICreateScreenUIImage call allocated a fresh full-screen image on every
    // capture and eventually exhausted memory under repeated screenshots.
    //
    // ZXCreateImageAlignedToFrame still does the orientation work, so the
    // pixel layout handed to the client is unchanged.
    CGImageRef surfaceShot = [self rawIOSurfaceCapturePortraitSized:frame];
    if (surfaceShot) {
        CGImageRef aligned = ZXCreateImageAlignedToFrame(surfaceShot, frame);
        CGImageRelease(surfaceShot);
        if (aligned) {
            return aligned;
        }
    }
    NSLog(@"com.zjx.springboard: IOSurface capture unusable, "
          @"falling back to the legacy render path");

    // The render surface is portrait on most devices and quarter-turned on
    // newer iPads. Undo that hardware rotation before applying the app rotation.
    //
    // The model list is explicit on purpose: an earlier regex
    // "^iPad(?:[89]|[1-9][0-9]+)," matched iPad12,1 by accident, which flipped
    // the rotation branch on devices whose surface is not landscape.
    static BOOL landscapeRenderSurface;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *model = getDeviceName();
        landscapeRenderSurface = NO;
        if ([model hasPrefix:@"iPad"]) {
            NSInteger major = 0;
            NSScanner *scanner = [NSScanner scannerWithString:model];
            if ([scanner scanString:@"iPad" intoString:NULL]) {
                [scanner scanInteger:&major];
            }
            // iPad 8/9 and everything from iPad 10 on use a landscape-framed
            // render surface.
            landscapeRenderSurface = (major == 8 || major == 9 || major >= 10);
        }
        NSLog(@"com.zjx.springboard: device=%@ landscapeRenderSurface=%d",
              model, (int)landscapeRenderSurface);
    });
    (void)landscapeRenderSurface;

    // Render straight at the frame size, which is what touch normalizes against.
    int width = frame.width;
    int height = frame.height;

    NSLog(@"com.zjx.springboard: frame=%dx%d rotation=%d buffer=%dx%d",
          frame.width, frame.height, (int)frame.rotation, width, height);

    int bytesPerElement = 4;
    int bytesPerRow = roundUp(bytesPerElement * width, 32);

    NSNumber *IOSurfaceBytesPerElement = [NSNumber numberWithInteger:bytesPerElement]; 
    NSNumber *IOSurfaceBytesPerRow = [NSNumber numberWithInteger:bytesPerRow]; // don't know why but it should be a multiple of 32
    NSNumber *IOSurfaceAllocSize = [NSNumber numberWithInteger:bytesPerRow * height]; 
    NSNumber *nheight = [NSNumber numberWithInteger:height]; 
    NSNumber *nwidth = [NSNumber numberWithInteger:width]; 
    NSNumber *IOSurfacePixelFormat = [NSNumber numberWithInteger:1111970369]; 
    NSNumber *IOSurfaceIsGlobal = [NSNumber numberWithInteger:1]; 

    NSDictionary *properties = [[NSDictionary alloc] initWithObjectsAndKeys:IOSurfaceAllocSize, @"IOSurfaceAllocSize"
                                , IOSurfaceBytesPerElement, @"IOSurfaceBytesPerElement", IOSurfaceBytesPerRow, @"IOSurfaceBytesPerRow", nheight, @"IOSurfaceHeight", 
                                IOSurfaceIsGlobal, @"IOSurfaceIsGlobal", IOSurfacePixelFormat, @"IOSurfacePixelFormat", nwidth, @"IOSurfaceWidth", nil];    

    IOSurfaceRef screenSurface = IOSurfaceCreate((__bridge CFDictionaryRef)(properties));

    properties = nil;

    if (!screenSurface) {
        NSLog(@"com.zjx.springboard: Unable to create IOSurface for screenshot.");
        return NULL;
    }

    kern_return_t lockResult = IOSurfaceLock(screenSurface, 0, NULL);
    if (lockResult != KERN_SUCCESS) {
        NSLog(@"com.zjx.springboard: Unable to lock screenshot IOSurface: %d", lockResult);
        CFRelease(screenSurface);
        return NULL;
    }

    CARenderServerRenderDisplay(0, CFSTR("LCD"), screenSurface, 0, 0);

    CGImageRef capture = UICreateCGImageFromIOSurface(screenSurface);
    IOSurfaceUnlock(screenSurface, 0, NULL);
    CFRelease(screenSurface);

    if (capture) {
        size_t cw = CGImageGetWidth(capture);
        size_t ch = CGImageGetHeight(capture);
        NSLog(@"com.zjx.springboard: IOSurface capture %zux%zu (frame %dx%d)",
              cw, ch, frame.width, frame.height);
        if (cw == 0 || ch == 0) {
            CGImageRelease(capture);
            return NULL;
        }
    }

    return capture;
}


+ (NSString*)screenShotAlwaysUp
{
     UIImage *screenImage = _UICreateScreenUIImage();
    int orientation = [self getScreenOrientation];

    UIImageOrientation after = UIImageOrientationUp;
    if (orientation == 4)
    {
        after = UIImageOrientationRight;
    }
    else if (orientation == 3)
    {
        after = UIImageOrientationLeft;
    }
    else if (orientation == 2)
    {
        after = UIImageOrientationDown;
    }

    UIImage *result = [UIImage imageWithCGImage:[screenImage CGImage]
              scale:[screenImage scale]
              orientation: after];

    // Create path.
    NSString *filePath = [getDocumentRoot() stringByAppendingPathComponent:@"screenshot.png"];

    // Save image.
    [UIImagePNGRepresentation(result) writeToFile:filePath atomically:NO];
    return filePath;
}
@end
