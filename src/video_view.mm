#import "video_view.h"

namespace video {

void VideoView::Setup() {
    if (view_ != nil) return;   // create once, then reuse
    CreateLayer();
    PushLayerInView();
    is_rendering_ = true;
}

void VideoView::Destroy() {
    // Step 2: stop the frame queue here, before releasing anything.
    NSWindow* window = view_.window;
    if (window.contentView == view_) window.contentView = nil;   // the window also keeps the view alive
    view_ = nil;
    layer_ = nil;
    is_rendering_ = false;
}

void VideoView::CreateLayer() {
    layer_ = [[AVSampleBufferDisplayLayer alloc] init];
    layer_.videoGravity = AVLayerVideoGravityResizeAspect;   // keep the video's shape
    layer_.backgroundColor = NSColor.blackColor.CGColor;     // shown until the first frame
}

void VideoView::PushLayerInView() {
    view_ = [[NSView alloc] initWithFrame:NSZeroRect];   // the window sizes it
    view_.layer = layer_;       // set the layer before wantsLayer, or AppKit makes its own
    view_.wantsLayer = YES;
}

void VideoView::SendFrame(CVPixelBufferRef pixels) {
    if (pixels == nullptr || !PrepareFrame()) return;
    CMSampleBufferRef sample = WrapFrame(pixels);
    if (sample == nullptr) return;
    PushFrame(sample);
    CFRelease(sample);   // the renderer keeps its own hold on it
}

bool VideoView::PrepareFrame() {
    AVSampleBufferVideoRenderer* renderer = layer_.sampleBufferRenderer;
    if (renderer.status == AVQueuedSampleBufferRenderingStatusFailed) {
        NSLog(@"VideoView: renderer failed: %@", renderer.error);
        [renderer flush];
    } else if (renderer.requiresFlushToResumeDecoding) {
        [renderer flush];
    }
    return renderer.isReadyForMoreMediaData;
}

CMSampleBufferRef VideoView::WrapFrame(CVPixelBufferRef pixels) {
    // The label: size and pixel format.
    CMVideoFormatDescriptionRef format = nullptr;
    if (CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, pixels, &format) != noErr) return nullptr;

    // The envelope: picture + label + time.
    CMSampleTimingInfo timing = { kCMTimeInvalid, CMClockGetTime(CMClockGetHostTimeClock()), kCMTimeInvalid };
    CMSampleBufferRef sample = nullptr;
    OSStatus result = CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, pixels, format, &timing, &sample);
    CFRelease(format);
    if (result != noErr) return nullptr;

    // Live video: show it now, don't wait for its time.
    CFArrayRef list = CMSampleBufferGetSampleAttachmentsArray(sample, true);
    auto info = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(list, 0);
    CFDictionarySetValue(info, kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
    return sample;
}

void VideoView::PushFrame(CMSampleBufferRef buffer) {
    [layer_.sampleBufferRenderer enqueueSampleBuffer:buffer];
}

}
