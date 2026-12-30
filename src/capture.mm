#import "capture.h"
#include <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#include <atomic>
#include <mutex>

Frame Capture(CGWindowID hidden_window) {
    static std::mutex mutex;                 // protects newest
    static Frame newest;
    static std::atomic<bool> busy{false};    // one screenshot at a time

    // macOS asks the user once. After allowing it, the app must be restarted.
    if (!CGPreflightScreenCaptureAccess()) {
        static bool asked = CGRequestScreenCaptureAccess();
        (void)asked;
        return nullptr;
    }

    if (!busy.exchange(true)) {
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES
            completionHandler:^(SCShareableContent* content, NSError* error) {
            // 1. Find the main screen, and the window to leave out
            SCDisplay* screen = nil;
            for (SCDisplay* display in content.displays)
                if (display.displayID == CGMainDisplayID()) screen = display;
            if (screen == nil) {
                NSLog(@"Capture: no screen found: %@", error);
                busy = false;
                return;
            }
            NSMutableArray<SCWindow*>* hidden = [NSMutableArray array];
            for (SCWindow* window in content.windows)
                if (window.windowID == hidden_window) [hidden addObject:window];

            // 2. Full screen, full resolution
            SCContentFilter* filter = [[SCContentFilter alloc] initWithDisplay:screen excludingWindows:hidden];
            SCStreamConfiguration* config = [[SCStreamConfiguration alloc] init];
            config.width = (size_t)(filter.contentRect.size.width * filter.pointPixelScale);
            config.height = (size_t)(filter.contentRect.size.height * filter.pointPixelScale);
            config.pixelFormat = kCVPixelFormatType_32BGRA;

            // 3. Take the picture and keep it for the next call
            [SCScreenshotManager captureSampleBufferWithFilter:filter configuration:config
                completionHandler:^(CMSampleBufferRef sample, NSError* captureError) {
                CVPixelBufferRef pixels = sample ? CMSampleBufferGetImageBuffer(sample) : nullptr;
                if (pixels != nullptr) {
                    Frame frame(CVPixelBufferRetain(pixels), CVPixelBufferRelease);
                    std::lock_guard<std::mutex> lock(mutex);
                    newest.swap(frame);
                } else {
                    NSLog(@"Capture: screenshot failed: %@", captureError);
                }
                busy = false;
            }];
        }];
    }

    std::lock_guard<std::mutex> lock(mutex);
    return std::move(newest);   // take it, so the same picture is not shown twice
}

// ---- Realtime capture: macOS keeps sending pictures until the stream is stopped ----

static std::mutex g_stream_mutex;            // protects everything below
static Frame g_stream_newest;
static SCStream* g_stream = nil;
static id g_receiver = nil;
static bool g_started = false;               // starting or running
static int g_generation = 0;                 // changes on stop, so late callbacks are ignored
static CGWindowID g_hidden_window = 0;
static CFAbsoluteTime g_retry_at = 0;        // after a failure, wait before trying again
static FrameHandler g_handler = nullptr;     // gets pictures as they arrive

// Forgets the current stream after a failure. The lock must be held.
static void StreamFailed() {
    g_generation++;
    g_stream = nil;
    g_receiver = nil;
    g_stream_newest.reset();
    g_started = false;
    g_retry_at = CFAbsoluteTimeGetCurrent() + 1.0;
}

@interface StreamReceiver : NSObject <SCStreamOutput, SCStreamDelegate>
@property(nonatomic) int generation;
@end

@implementation StreamReceiver
- (void)stream:(SCStream*)stream didOutputSampleBuffer:(CMSampleBufferRef)sample
        ofType:(SCStreamOutputType)type {
    // Only complete pictures. The others (idle, blank) carry nothing new.
    NSArray* attachments = (__bridge NSArray*)CMSampleBufferGetSampleAttachmentsArray(sample, false);
    NSNumber* status = attachments.firstObject[SCStreamFrameInfoStatus];
    if (status == nil || status.integerValue != SCFrameStatusComplete) return;
    CVPixelBufferRef pixels = CMSampleBufferGetImageBuffer(sample);
    if (pixels == nullptr) return;

    FrameHandler handler;
    {
        std::lock_guard<std::mutex> lock(g_stream_mutex);
        if (self.generation != g_generation) return;
        handler = g_handler;
    }
    if (handler != nullptr) {
        handler(pixels);   // outside the lock, so the handler can never deadlock with a stop
        return;
    }
    Frame frame(CVPixelBufferRetain(pixels), CVPixelBufferRelease);
    std::lock_guard<std::mutex> lock(g_stream_mutex);
    if (self.generation == g_generation) g_stream_newest.swap(frame);
}

- (void)stream:(SCStream*)stream didStopWithError:(NSError*)error {
    NSLog(@"Capture: stream stopped: %@", error);
    std::lock_guard<std::mutex> lock(g_stream_mutex);
    if (self.generation == g_generation) StreamFailed();
}
@end

// Runs on a background queue, once the list of windows is known.
static void StartStream(SCShareableContent* content, NSError* error,
                        CGWindowID hidden_window, int generation) {
    std::lock_guard<std::mutex> lock(g_stream_mutex);
    if (generation != g_generation) return;   // stopped in the meantime

    SCDisplay* screen = nil;
    for (SCDisplay* display in content.displays)
        if (display.displayID == CGMainDisplayID()) screen = display;
    NSMutableArray<SCWindow*>* hidden = [NSMutableArray array];
    for (SCWindow* window in content.windows)
        if (window.windowID == hidden_window) [hidden addObject:window];
    // A stream keeps its filter, so never start while the window to hide is not listed yet.
    if (screen == nil || (hidden_window != kCGNullWindowID && hidden.count == 0)) {
        NSLog(@"Capture: screen or window not found, trying again: %@", error);
        StreamFailed();
        return;
    }

    SCContentFilter* filter = [[SCContentFilter alloc] initWithDisplay:screen excludingWindows:hidden];
    SCStreamConfiguration* config = [[SCStreamConfiguration alloc] init];
    config.width = (size_t)(filter.contentRect.size.width * filter.pointPixelScale);
    config.height = (size_t)(filter.contentRect.size.height * filter.pointPixelScale);
    config.pixelFormat = kCVPixelFormatType_32BGRA;
    config.minimumFrameInterval = CMTimeMake(1, 60);
    config.queueDepth = 5;

    StreamReceiver* receiver = [[StreamReceiver alloc] init];
    receiver.generation = generation;
    SCStream* stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:receiver];
    NSError* outputError = nil;
    if (![stream addStreamOutput:receiver
                            type:SCStreamOutputTypeScreen
              sampleHandlerQueue:dispatch_queue_create("capture.frames", DISPATCH_QUEUE_SERIAL)
                           error:&outputError]) {
        NSLog(@"Capture: cannot add output: %@", outputError);
        StreamFailed();
        return;
    }
    g_stream = stream;
    g_receiver = receiver;

    [stream startCaptureWithCompletionHandler:^(NSError* startError) {
        std::lock_guard<std::mutex> lock(g_stream_mutex);
        if (generation != g_generation) {
            // Stopped while starting.
            [stream stopCaptureWithCompletionHandler:nil];
        } else if (startError != nil) {
            NSLog(@"Capture: cannot start stream: %@", startError);
            StreamFailed();
        }
    }];
}

void SetStreamHandler(FrameHandler handler) {
    std::lock_guard<std::mutex> lock(g_stream_mutex);
    g_handler = handler;
}

Frame CaptureStream(CGWindowID hidden_window) {
    static bool allowed = false;   // asked every time only until it is granted
    if (!allowed && !(allowed = CGPreflightScreenCaptureAccess())) {
        static bool asked = CGRequestScreenCaptureAccess();
        (void)asked;
        return nullptr;
    }

    // A new window (after hide and show) needs a new filter, so start over.
    bool changed;
    {
        std::lock_guard<std::mutex> lock(g_stream_mutex);
        changed = g_started && hidden_window != g_hidden_window;
    }
    if (changed) StopCaptureStream();

    std::lock_guard<std::mutex> lock(g_stream_mutex);
    if (!g_started && CFAbsoluteTimeGetCurrent() >= g_retry_at) {
        g_started = true;
        g_hidden_window = hidden_window;
        int generation = g_generation;
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES
            completionHandler:^(SCShareableContent* content, NSError* error) {
            StartStream(content, error, hidden_window, generation);
        }];
    }
    return std::move(g_stream_newest);   // take it, so the same picture is not shown twice
}

void StopCaptureStream() {
    SCStream* stream = nil;
    {
        std::lock_guard<std::mutex> lock(g_stream_mutex);
        stream = g_stream;
        g_generation++;
        g_stream = nil;
        g_receiver = nil;
        g_stream_newest.reset();
        g_started = false;
        g_retry_at = 0;
    }
    [stream stopCaptureWithCompletionHandler:nil];
}
