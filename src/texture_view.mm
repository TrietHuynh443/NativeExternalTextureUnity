#include <AppKit/AppKit.h>
#include <Foundation/Foundation.h>
#include <memory>
#include <mutex>
#include <objc/objc.h>
#import "capture.h"
#import "video_view.h"

static NSWindow* g_window = nil;
// Only the main thread changes g_video_view, and it holds the lock to do so.
// Any other thread must hold the lock while using it.
static std::mutex g_video_mutex;
static std::unique_ptr<video::VideoView> g_video_view;   // kept when the window is destroyed

CGSize window_screen_size() {
    NSWindow* app = NSApp.mainWindow ?: NSApp.windows.firstObject;
    auto screen = app.screen;
    if (screen == nil) return CGSize();
    return screen.frame.size;
}

// Size in points of the screen the window is on.
extern "C" void screen_size(float* width, float* height) {
    CGSize size = window_screen_size();
    *width = size.width;
    *height = size.height;
}

NSRect get_rect(float x, float y, float width, float height)
{
    NSWindow* app = NSApp.mainWindow ?: NSApp.windows.firstObject;
    if(app == nil) return NSRect();
    NSRect content = [app contentRectForFrameRect:app.frame];
    NSRect rect = NSMakeRect(content.origin.x + x,
                             NSMaxY(content) - y - height,
                             width, height);
    // Keep only the part inside the app window. Empty when the box is fully outside.
    return NSIntersectionRect(rect, content);
}

NSWindow* CreateBorderlessWindow(NSRect rect)
{
    return [[NSWindow alloc]
            initWithContentRect:rect
              styleMask:NSWindowStyleMaskBorderless
                backing:NSBackingStoreBuffered
                  defer:NO];
}


// x, y, width, height are screen points, measured from the top-left of the main screen.
extern "C" void show(float x, float y, float width, float height) {
    NSWindow* app = NSApp.mainWindow ?: NSApp.windows.firstObject;
    if (app == nil || !NSThread.isMainThread) return;
    // AppKit measures from the bottom-left of the main screen, so flip y.
    
    // Whole points, as AppKit stores them, so an unchanged box compares equal below.
    NSRect frame = NSIntegralRectWithOptions(get_rect(x, y, width, height), NSAlignAllEdgesNearest);
    if (NSIsEmptyRect(frame)) {
        if (g_window == nil) return;
        StopCaptureStream();   // nothing to show, so stop filming
        [g_window.parentWindow removeChildWindow:g_window];
        [g_window orderOut:nil];
        g_window = nil;
        return;
    }

    if (g_window == nil) {
        NSWindow* app = NSApp.mainWindow ?: NSApp.windows.firstObject;
        if (app == nil) return;

        g_window = CreateBorderlessWindow(frame);
        g_window.releasedWhenClosed = NO;
        g_window.backgroundColor = NSColor.systemPinkColor;
        if (g_video_view) g_window.contentView = g_video_view->View();   // back after hide
        g_window.ignoresMouseEvents = YES;   // clicks go to Unity
        [app addChildWindow:g_window ordered:NSWindowAbove];   // add once, not every frame
    }

    // Called every frame: only move the window when the box really changed.
    if (!NSEqualRects(g_window.frame, frame)) [g_window setFrame:frame display:YES];

    // While rendering, keep the stream running: this starts it again after the window
    // was recreated or the stream failed. Does next to nothing when it already runs.
    // Pictures reach the view by themselves, through show_frame.
    if (g_video_view) CaptureStream((CGWindowID)g_window.windowNumber);
}

// Called on the capture thread for each new picture.
static void show_frame(CVPixelBufferRef pixels) {
    std::lock_guard<std::mutex> lock(g_video_mutex);   // stop_render can't destroy the view meanwhile
    if (g_video_view) g_video_view->SendFrame(pixels);
}

extern "C" void start_render() {
    if (!NSThread.isMainThread || !g_window) return;
    if (!g_video_view) {
        auto created = std::make_unique<video::VideoView>();
        created->Setup();
        std::lock_guard<std::mutex> lock(g_video_mutex);
        g_video_view = std::move(created);   // other threads see it only when it is ready
    }
    g_window.contentView = g_video_view->View();
    SetStreamHandler(show_frame);
}

extern "C" bool is_rendering() {
    std::lock_guard<std::mutex> lock(g_video_mutex);
    return g_video_view != nullptr && g_video_view->IsRendering();
}

extern "C" void stop_render() {
    if (!NSThread.isMainThread) return;
    StopCaptureStream();
    std::unique_ptr<video::VideoView> old;
    {
        std::lock_guard<std::mutex> lock(g_video_mutex);
        old = std::move(g_video_view);   // now empty for every thread
    }
    if (old) old->Destroy();   // outside the lock, so other threads don't wait for AppKit
}

extern "C" void hide() {
    if (!NSThread.isMainThread) return;
    StopCaptureStream();
    [g_window.parentWindow removeChildWindow:g_window];
    [g_window orderOut:nil];
    g_window = nil;
}


// input --> local unity position