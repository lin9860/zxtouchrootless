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

+ (CGImageRef)createScreenShotCGImageRef
{
    ZXScreenFrame frame = [self getScreenFrame];
    if (frame.width <= 0 || frame.height <= 0) {
        return NULL;
    }

    // The render surface is portrait on most devices and quarter-turned on
    // newer iPads. Undo that hardware rotation before applying the app rotation.
    static BOOL landscapeRenderSurface;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        landscapeRenderSurface = [getDeviceName() rangeOfString:@"^iPad(?:[89]|[1-9][0-9]+),"
                                                       options:NSRegularExpressionSearch].location != NSNotFound;
    });
    // CARenderServerRenderDisplay only ever fills a portrait-oriented surface
    // completely. Allocating it at the landscape frame size (2160x1620) left the
    // right 540px blank on iPads, which is why the old code had to fall back to
    // _UICreateScreenUIImage - and that path allocates a fresh full-screen image
    // on every call, exhausting SpringBoard's heap under repeated captures.
    //
    // Allocating the surface at the portrait physical size (1620x2160) keeps the
    // capture on the GPU-backed IOSurface path, so memory stays flat, and the
    // quarter turn below brings it back to the frame orientation.
    int width = (frame.width < frame.height) ? frame.width : frame.height;
    int height = (frame.width < frame.height) ? frame.height : frame.width;
    NSLog(@"com.zjx.springboard: frame=%dx%d rot=%d surface=%dx%d",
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

    // UIImage rotation is clockwise in screen coordinates. The render surface
    // on newer iPads needs one additional clockwise quarter turn.
    // The surface is portrait now, so a rotated frame needs exactly one quarter
    // turn and an upside-down frame needs a half turn.
    UIImageOrientation rotation;
    switch (frame.rotation) {
        case ZXFrameRotatedLeft: rotation = UIImageOrientationLeft; break;
        case ZXFrameRotatedRight: rotation = UIImageOrientationRight; break;
        case ZXFrameUpsideDown: rotation = UIImageOrientationDown; break;
        default: rotation = UIImageOrientationUp; break;
    }
    if (!capture || rotation == UIImageOrientationUp) {
        return capture;
    }

    UIImage *image = [UIImage imageWithCGImage:capture scale:1.0 orientation:rotation];
    CGImageRelease(capture);

    // Draw straight into a bitmap context at the frame size. This keeps exactly
    // one backing store alive for the duration of the call, instead of the extra
    // UIImage that UIGraphicsBeginImageContextWithOptions produced.
    size_t outW = (size_t)frame.width;
    size_t outH = (size_t)frame.height;
    size_t bpr = outW * 4;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    if (!cs) {
        return NULL;
    }
    CGContextRef ctx = CGBitmapContextCreate(NULL, outW, outH, 8, bpr, cs,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        return NULL;
    }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    UIGraphicsPushContext(ctx);
    [image drawInRect:CGRectMake(0, 0, outW, outH)];
    UIGraphicsPopContext();
    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!result) {
        return NULL;
    }
    NSLog(@"com.zjx.springboard: output=%zux%zu frame=%dx%d",
          CGImageGetWidth(result), CGImageGetHeight(result), frame.width, frame.height);
    return result;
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
