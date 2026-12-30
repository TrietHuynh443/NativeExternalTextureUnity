// Standalone test for Capture() in src/capture.mm. Run it with test/run_capture_test.sh.
// It reads screen pixels in memory only. Nothing is saved to disk.
// Exit code: 0 = all passed, 1 = a test failed, 2 = no Screen Recording permission.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <cstdio>
#include "capture.h"

static int failures = 0;

static void check(bool ok, const char* name) {
    printf("%s  %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok) failures++;
}

// Lets AppKit draw, and waits a little.
static void pump(double seconds) {
    [CATransaction flush];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// Calls Capture until it returns a picture, or gives up.
static Frame waitFrame(CGWindowID hidden, double timeout = 5.0) {
    NSDate* end = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while (end.timeIntervalSinceNow > 0) {
        if (Frame frame = Capture(hidden)) return frame;
        pump(0.005);
    }
    return nullptr;
}

// Skips pictures that may have been asked for before the last change on screen.
static Frame freshFrame(CGWindowID hidden) {
    pump(0.5);
    Frame frame;
    for (int i = 0; i < 3; i++) frame = waitFrame(hidden);
    return frame;
}

// True when the pixel in the middle of the test window is magenta.
// x and y are fractions of the picture, from its top-left.
static bool isMagenta(const Frame& frame, double x, double y) {
    CVPixelBufferRef pixels = frame.get();
    CVPixelBufferLockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
    auto base = static_cast<const uint8_t*>(CVPixelBufferGetBaseAddress(pixels));
    size_t column = (size_t)(x * (CVPixelBufferGetWidth(pixels) - 1));
    size_t row = (size_t)(y * (CVPixelBufferGetHeight(pixels) - 1));
    const uint8_t* bgra = base + row * CVPixelBufferGetBytesPerRow(pixels) + column * 4;
    int b = bgra[0], g = bgra[1], r = bgra[2];
    CVPixelBufferUnlockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
    printf("      pixel r=%d g=%d b=%d\n", r, g, b);
    // Loose limits: the display's color profile shifts the values.
    return r > 180 && g < 110 && b > 180;
}

int main() {
    @autoreleasepool {
        setvbuf(stdout, nullptr, _IONBF, 0);

        if (!CGPreflightScreenCaptureAccess()) {
            CGRequestScreenCaptureAccess();
            printf("No Screen Recording permission.\n"
                   "Allow your terminal in System Settings > Privacy & Security > "
                   "Screen & System Audio Recording, restart it, and run again.\n");
            return 2;
        }

        [NSApplication sharedApplication];
        NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;

        // 1. The call never waits, so the first one has nothing to give.
        NSDate* start = [NSDate date];
        Frame first = Capture(0);
        check(-start.timeIntervalSinceNow < 0.1, "first call returns without waiting");
        check(first == nullptr, "first call returns nullptr");

        // 2. A picture arrives.
        Frame frame = waitFrame(0);
        check(frame != nullptr, "a picture arrives within 5 seconds");
        if (!frame) return 1;

        // 3. The same picture is not handed out twice (the next one is not ready this fast).
        check(Capture(0) == nullptr, "call right after a picture returns nullptr");

        // 4. Size and format.
        CGDisplayModeRef mode = CGDisplayCopyDisplayMode(CGMainDisplayID());
        size_t width = CGDisplayModeGetPixelWidth(mode);
        size_t height = CGDisplayModeGetPixelHeight(mode);
        CGDisplayModeRelease(mode);
        printf("      picture %zux%zu, display %zux%zu\n",
               CVPixelBufferGetWidth(frame.get()), CVPixelBufferGetHeight(frame.get()), width, height);
        check(CVPixelBufferGetWidth(frame.get()) == width &&
              CVPixelBufferGetHeight(frame.get()) == height, "picture has the display's pixel size");
        check(CVPixelBufferGetPixelFormatType(frame.get()) == kCVPixelFormatType_32BGRA,
              "picture is 32BGRA");

        // 5. The hidden window is left out. A magenta box is put in the middle of the main screen.
        NSRect screen = NSScreen.screens.firstObject.frame;
        NSRect box = NSMakeRect(NSMidX(screen) - 150, NSMidY(screen) - 150, 300, 300);
        NSWindow* window = [[NSWindow alloc] initWithContentRect:box
                                                       styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        window.releasedWhenClosed = NO;
        window.backgroundColor = [NSColor colorWithSRGBRed:1 green:0 blue:1 alpha:1];
        window.level = NSScreenSaverWindowLevel;
        [window orderFrontRegardless];

        Frame shown = freshFrame(0);
        check(shown && isMagenta(shown, 0.5, 0.5), "window is in the picture when not hidden");

        Frame hidden = freshFrame((CGWindowID)window.windowNumber);
        check(hidden && !isMagenta(hidden, 0.5, 0.5), "hidden_window is left out of the picture");
        [window orderOut:nil];

        // 6. A held picture stays usable after newer ones arrive.
        check(CVPixelBufferGetWidth(frame.get()) == width, "old picture is still valid");

        // 7. Speed. Reported only, no pass or fail.
        int count = 0;
        NSDate* end = [NSDate dateWithTimeIntervalSinceNow:3];
        while (end.timeIntervalSinceNow > 0) {
            @autoreleasepool {
                if (Capture(0)) count++;
                pump(0.001);
            }
        }
        printf("INFO  %.1f pictures per second\n", count / 3.0);

        printf("\n%d failed\n", failures);
        return failures == 0 ? 0 : 1;
    }
}
