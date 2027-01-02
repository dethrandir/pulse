#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

extern void *blood_mac_nswindow(uint64_t host);

uint64_t pulse_mac_probe_identity(void) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    printf("bundle=%s pid=%d Metal=%s\n",
           NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "(none)",
           getpid(), device.name.UTF8String ?: "(none)");
    fflush(stdout);
    return 0;
}

uint64_t pulse_mac_probe_inspect(uint64_t host) {
    NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
    NSScreen *screen = window.screen;
    printf("window=%s visible=%d key=%d screen=%d top gap=%.1f\n",
           window.className.UTF8String ?: "(none)", window.isVisible,
           window.isKeyWindow, screen != nil,
           screen ? NSMaxY(screen.visibleFrame) - NSMaxY(window.frame) : 0.0);

    const bool allowed = CGPreflightPostEventAccess();
    printf("CGPreflightPostEventAccess=%d\n", allowed);
    if (allowed && [window isKindOfClass:NSPanel.class]) {
        CGEventRef down = CGEventCreateKeyboardEvent(NULL, 0, true);
        CGEventRef up = CGEventCreateKeyboardEvent(NULL, 0, false);
        if (down && up) {
            CGEventPost(kCGHIDEventTap, down);
            CGEventPost(kCGHIDEventTap, up);
            puts("posted CGEvent A down/up");
        }
        if (down) CFRelease(down);
        if (up) CFRelease(up);
    }
    fflush(stdout);
    return 0;
}
