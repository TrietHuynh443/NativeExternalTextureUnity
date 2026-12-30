#pragma once
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

namespace video {
    class VideoView {
        public:
            // Creates the layer and the view. Main thread only. Safe to call again.
            void Setup();
            // Takes the view out of its window and releases it. Main thread only. Safe to call again.
            void Destroy();

            // Shows one frame: prepare, wrap, push. The caller still owns pixels.
            void SendFrame(CVPixelBufferRef pixels);

            // The view to put in a window. nil until Setup() is called.
            NSView* View() const { return view_; }
            
            bool IsRendering() const {return is_rendering_;}
            
            
        private:
            void CreateLayer();
            void PushLayerInView();

            // Recovers from errors. Returns false when this frame should be dropped.
            bool PrepareFrame();
            // Returns nullptr on failure. The caller must CFRelease the result.
            CMSampleBufferRef WrapFrame(CVPixelBufferRef pixels);
            void PushFrame(CMSampleBufferRef sample);
            
            AVSampleBufferDisplayLayer* layer_ = nil;
            NSView* view_ = nil;
            bool is_rendering_ = false;
            
    };
}
