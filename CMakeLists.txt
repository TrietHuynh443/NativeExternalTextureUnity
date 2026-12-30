cmake_minimum_required(VERSION 4.2.0)
project(NativeVideo LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

add_library(TextureView SHARED ./src/texture_view.mm ./src/video_view.mm ./src/capture.mm)
set_target_properties(TextureView PROPERTIES BUNDLE TRUE)
target_compile_options(TextureView PRIVATE -fobjc-arc)
if(APPLE)
target_link_libraries(TextureView PRIVATE 
    "-framework AppKit"
    "-framework QuartzCore"
    "-framework AVFoundation"
    "-framework CoreMedia"
    "-framework CoreVideo"
    "-framework ScreenCaptureKit"
)
endif()
