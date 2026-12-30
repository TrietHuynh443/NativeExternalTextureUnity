// Live demo: a window that shows what Capture() sees. Run it with test/run_capture_demo.sh.
// Close the window or press Ctrl+C to stop. Nothing is saved to disk.
#import <AppKit/AppKit.h>
#include <cstdio>
#include "capture.h"
#include "video_view.h"

@interface Demo : NSObject <NSApplicationDelegate>
@end

@implementation Demo
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)app {
    return YES;
}
@end

int main() {
    @autoreleasepool {
        if (!CGPreflightScreenCaptureAccess()) {
            CGRequestScreenCaptureAccess();
            printf("No Screen Recording permission. Allow your terminal, restart it, and run again.\n");
            return 2;
        }

        [NSApplication sharedApplication];
        NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
        Demo* demo = [[Demo alloc] init];
        NSApp.delegate = demo;

        // Half the main screen, in its middle.
        NSRect screen = NSScreen.screens.firstObject.frame;
        NSRect rect = NSMakeRect(NSMidX(screen) - screen.size.width / 4,
                                 NSMidY(screen) - screen.size.height / 4,
                                 screen.size.width / 2, screen.size.height / 2);
        NSWindow* window = [[NSWindow alloc]
            initWithContentRect:rect
                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                NSWindowStyleMaskResizable
                        backing:NSBackingStoreBuffered
                          defer:NO];
        window.releasedWhenClosed = NO;
        window.level = NSFloatingWindowLevel;   // stays on top while you use other apps

        static video::VideoView view;
        view.Setup();
        window.contentView = view.View();
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];

        // The same work as render() in the plugin, 60 times a second.
        __block int count = 0;
        NSTimer* render = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer*) {
            if (Frame frame = CaptureStream((CGWindowID)window.windowNumber)) {
                view.SendFrame(frame.get());
                count++;
            }
        }];
        NSTimer* title = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer*) {
            window.title = [NSString stringWithFormat:@"Capture demo: %d pictures per second", count];
            count = 0;
        }];
        // Common modes: keeps running while the window is dragged or resized.
        [NSRunLoop.mainRunLoop addTimer:render forMode:NSRunLoopCommonModes];
        [NSRunLoop.mainRunLoop addTimer:title forMode:NSRunLoopCommonModes];

        [NSApp run];
    }
    return 0;
}
