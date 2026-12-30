#import <AppKit/AppKit.h>

NSView* CreateViewBox(){
    NSView* viewBox = [[NSView alloc] initWithFrame:NSMakeRect(100, 50, 320, 180)];
    viewBox.wantsLayer = YES;
    viewBox.layer.backgroundColor = NSColor.systemPinkColor.CGColor;
    return viewBox;
}

NSWindow* CreateBorderlessWindow(NSRect rect)
{
    return [[NSWindow alloc]
            initWithContentRect:rect
              styleMask:NSWindowStyleMaskBorderless
                backing:NSBackingStoreBuffered
                  defer:NO];
}

void run_window() {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

    NSWindow* window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 640, 360)
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                    backing:NSBackingStoreBuffered
                      defer:NO];
    [window center];
    [window standardWindowButton:NSWindowCloseButton].hidden = YES;
    [window standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;
    [window standardWindowButton:NSWindowZoomButton].hidden = YES;
    [window makeKeyAndOrderFront:nil];
    NSView* viewBox = CreateViewBox();
    [window.contentView addSubview:viewBox];
    
    [NSApp activateIgnoringOtherApps:YES];
    [NSApp run];
}