#include <errno.h>
#include <stdint.h>
#include <sys/stat.h>
#include <unistd.h>

int32_t pulse_mac_private_dir(const char *path) {
    uid_t uid = geteuid();
    struct stat info;
    if (mkdir(path, 0700) != 0 && errno != EEXIST) {
        return 0;
    }
    // Never use an existing symlink, another user's directory, or a shared directory.
    return lstat(path, &info) == 0 && S_ISDIR(info.st_mode) &&
           info.st_uid == uid && (info.st_mode & 07777) == 0700;
}

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <fcntl.h>
#include <sys/event.h>

extern void *blood_mac_nswindow(uint64_t host);
extern uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);

#ifdef PULSE_MAC_SCENARIO
#include "scenario_macos.inc"
#endif

uint64_t pulse_mac_refresh(uint64_t host) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
        return window.screen.maximumFramesPerSecond * 1000ULL;
    }
}

void pulse_mac_raise(uint64_t host) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
        if (window) {
            [NSApp activate];
            [window makeKeyAndOrderFront:nil];
        }
    }
}

uint64_t pulse_mac_fonts(uint8_t *buffer, uint64_t capacity) {
    @autoreleasepool {
        NSArray<NSString *> *families = CFBridgingRelease(CTFontManagerCopyAvailableFontFamilyNames());
        NSMutableData *names = [NSMutableData data];
        for (NSString *family in families) {
            CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)family, 12, NULL);
            NSString *resolved = CFBridgingRelease(CTFontCopyFamilyName(font));
            bool mono = (CTFontGetSymbolicTraits(font) & kCTFontMonoSpaceTrait) != 0;
            CFRelease(font);
            if (mono && [family isEqualToString:resolved] && [family rangeOfString:@"\n"].location == NSNotFound) {
                [names appendData:[family dataUsingEncoding:NSUTF8StringEncoding]];
                [names appendBytes:"\n" length:1];
            }
        }
        if (names.length <= capacity) {
            [names getBytes:buffer length:names.length];
        }
        return names.length;
    }
}

int32_t pulse_mac_watch_start(void) {
    int fd = kqueue();
    if (fd >= 0) {
        fcntl(fd, F_SETFD, FD_CLOEXEC);
    }
    return fd;
}

static int32_t watch_add(int32_t queue, const char *path) {
    int fd = open(path, O_EVTONLY | O_CLOEXEC);
    if (fd < 0) {
        return -1;
    }
    struct stat info;
    if (fstat(fd, &info) != 0) {
        close(fd);
        return -1;
    }

    // Reuse an existing vnode registration. Its pathname can change between editor saves.
    static NSMutableDictionary<NSNumber *, NSString *> *paths;
    if (!paths) {
        paths = [NSMutableDictionary new];
    }
    NSString *name = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)];
    for (NSNumber *key in paths.allKeys) {
        if (![paths[key] isEqualToString:name]) {
            continue;
        }
        struct stat old;
        int previous = key.intValue;
        if (fstat(previous, &old) == 0 && old.st_dev == info.st_dev && old.st_ino == info.st_ino) {
            close(fd);
            return 0;
        }
        close(previous);
        [paths removeObjectForKey:key];
    }
    struct kevent change;
    EV_SET(&change, fd, EVFILT_VNODE, EV_ADD | EV_CLEAR,
           NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB | NOTE_DELETE | NOTE_RENAME | NOTE_REVOKE, 0, NULL);
    if (kevent(queue, &change, 1, NULL, 0, NULL) < 0) {
        close(fd);
        return -1;
    }
    paths[@(fd)] = name;
    return 0;
}

int32_t pulse_mac_watch_add(int32_t queue, const char *path) {
    @autoreleasepool {
        return watch_add(queue, path);
    }
}

int32_t pulse_mac_watch_drain(int32_t queue) {
    struct kevent events[16];
    const struct timespec immediate = {0, 0};
    return kevent(queue, NULL, 0, events, 16, &immediate);
}

uint64_t pulse_mac_frame(uint64_t host, uint64_t op, uint64_t arg) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
        if (!window) {
            return 0;
        }
        bool fullscreen = (window.styleMask & NSWindowStyleMaskFullScreen) != 0;
        switch (op) {
        case 1:
            window.titleVisibility = NSWindowTitleHidden;
            window.titlebarAppearsTransparent = YES;
            window.movableByWindowBackground = NO;
            [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidChangeScreenNotification
                object:window queue:nil usingBlock:^(NSNotification *note) {
                    blood_ui_post_event(host, 1, 0, 0, 0);
                }];
#ifdef PULSE_MAC_SCENARIO
            scenario_start(host, window);
#endif
            return 1;
        case 6:
            return fullscreen ? 1 : 0;
        case 8: {
            CGFloat right = 0;
            for (NSNumber *kind in @[@(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton)]) {
                NSButton *button = [window standardWindowButton:kind.unsignedIntegerValue];
                button.hidden = !arg;
                right = MAX(right, NSMaxX([button convertRect:button.bounds toView:nil]));
            }
            return fullscreen ? 0 : (uint64_t)ceil(right + 8);
        }
        case 9: {
            NSEvent *event = NSApp.currentEvent;
            if (fullscreen || event.window != window || event.type != NSEventTypeLeftMouseDown) {
                return 0;
            }
            if (event.clickCount == 2) {
                NSString *action = [[NSUserDefaults standardUserDefaults] stringForKey:@"AppleActionOnDoubleClick"];
                if ([action isEqualToString:@"Minimize"]) {
                    [window miniaturize:nil];
                } else if ([action isEqualToString:@"Fill"] && [window respondsToSelector:@selector(performZoom:)]) {
                    [window performZoom:nil];
                } else if (!action || [action isEqualToString:@"Maximize"] || [action isEqualToString:@"Zoom"]) {
                    [window performZoom:nil];
                }
            } else {
                [window performWindowDragWithEvent:event];
            }
            return 1;
        }
        default:
            return 0;
        }
    }
}
