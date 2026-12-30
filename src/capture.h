#pragma once

#include <CoreGraphics/CoreGraphics.h>
#include <CoreVideo/CoreVideo.h>
#include <memory>
#include <type_traits>

// One picture. It is released when the last Frame pointing to it goes away.
// Use frame.get() where a CVPixelBufferRef is needed.
using Frame = std::shared_ptr<std::remove_pointer_t<CVPixelBufferRef>>;

// Returns the newest picture of the whole main screen, or nullptr if there is no new one yet.
// Never waits: each call also asks for the next picture in the background.
// hidden_window is left out of the picture, so the video box does not film itself.
Frame Capture(CGWindowID hidden_window);

// Realtime version of Capture. The first call starts a stream, up to 60 pictures per second.
// Returns the newest picture, or nullptr if there is no new one since the last call.
// Call from one thread (the main thread).
Frame CaptureStream(CGWindowID hidden_window);

// With a handler set, each new picture goes straight to it, on a background thread,
// and CaptureStream only keeps the stream running (it returns nullptr).
using FrameHandler = void (*)(CVPixelBufferRef);
void SetStreamHandler(FrameHandler handler);

// Stops the stream. Safe to call when it is not running.
void StopCaptureStream();
