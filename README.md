# TextureView

A macOS native plugin for Unity that shows a live picture of the main screen in a box over the game. It captures with ScreenCaptureKit and displays with `AVSampleBufferDisplayLayer`, so pictures never pass through a Unity texture.

## Requirements

- macOS 14 or later
- CMake 4.2 or later, and the Xcode Command Line Tools
- Screen Recording permission (see [Permission](#permission))

## Build

```bash
cmake -S . -B build
cmake --build build
```

The result is `build/libTextureView.dylib`.

## Install in Unity

1. Quit the Unity Editor. Replacing a loaded plugin can crash it.
2. Copy the library into your Unity project:

   ```bash
   cp build/libTextureView.dylib <UnityProject>/Assets/Plugins/TextureView/MacOS/
   ```

3. Open the project again.

The C# wrapper (`TextureView.cs`, class `NativeOverlay`) lives in the Unity project, not in this repository. Attach it to a UI object with a `RectTransform`, and the video box follows that object.

## Plugin functions

| Function | What it does |
|---|---|
| `show(x, y, width, height)` | Creates or moves the video box. Points, from the top-left of the app window. Call every frame. |
| `hide()` | Removes the box and stops capturing. |
| `start_render()` | Starts showing video in the box. Call after `show()`. |
| `stop_render()` | Stops capturing and releases the video view. |
| `is_rendering()` | True between `start_render()` and `stop_render()`. |
| `screen_size(&width, &height)` | Size in points of the screen the app is on. |

Call them from the main thread.

In C#, mark the `bool` result so only one byte is read:

```csharp
[DllImport("TextureView")]
[return: MarshalAs(UnmanagedType.I1)]
static extern bool is_rendering();
```

## How it works

1. `start_render()` creates the video view and registers a frame handler.
2. `show()` keeps an `SCStream` running, which leaves the video box out of the picture.
3. The stream sends each new picture to the handler on a background thread, at up to 60 per second.
4. The handler puts the picture straight into the video view.

A screen that does not change sends no new pictures.

## Permission

Allow the app under **System Settings > Privacy & Security > Screen & System Audio Recording**, then quit and reopen it.

macOS may charge the permission to the app that launched yours. For the Unity Editor this can be **Unity Hub**, and for the scripts below it is your terminal. Without permission the box stays black.

To make macOS ask again for Unity Hub:

```bash
tccutil reset ScreenCapture com.unity3d.unityhub
```

## Try it without Unity

```bash
sh test/run_capture_demo.sh   # live window showing the stream
sh test/run_capture_test.sh   # checks the one-shot Capture() function
```

The test does not cover the stream.

## Files

| File | Contents |
|---|---|
| `src/capture.mm` | Screen capture: one-shot `Capture()` and the stream |
| `src/video_view.mm` | The view that displays the pictures |
| `src/texture_view.mm` | The functions Unity calls |
| `test/` | Demo and test programs |

## Limits

- macOS only.
- Captures the main display only, even if the app is on another one.
- The box is drawn above Unity, so Unity UI cannot cover it.
