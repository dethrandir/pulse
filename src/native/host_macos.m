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
#import <Carbon/Carbon.h>
#import <CoreText/CoreText.h>
#import <ServiceManagement/ServiceManagement.h>
#include <fcntl.h>
#include <math.h>
#include <locale.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void blood_mac_terminal_option_policy(uint64_t host, uint64_t sides);
extern void *blood_mac_nswindow(uint64_t host);
extern bool blood_mac_set_fallback_font(uint64_t host, const uint8_t *path, uint64_t path_len);
extern uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);

static NSString *find_bundled_symbols_path(void) {
    if (NSProcessInfo.processInfo.environment[@"PULSE_DISABLE_BUNDLED_SYMBOLS"] != nil) {
        NSString *val = NSProcessInfo.processInfo.environment[@"PULSE_DISABLE_BUNDLED_SYMBOLS"];
        if ([val isEqualToString:@"1"] || [val.lowercaseString isEqualToString:@"true"]) {
            return nil;
        }
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *res_url = [NSBundle.mainBundle URLForResource:@"PulseSymbols-Regular"
                                           withExtension:@"ttf"
                                            subdirectory:@"fonts"];
    if (res_url && [fm isReadableFileAtPath:res_url.path]) {
        return res_url.path;
    }
    NSString *exe_path = NSBundle.mainBundle.executablePath ?: NSProcessInfo.processInfo.arguments.firstObject;
    if (!exe_path) return nil;
    NSString *exe_dir = exe_path.stringByDeletingLastPathComponent;
    for (NSString *rel in @[@"fonts/PulseSymbols-Regular.ttf",
                            @"assets/fonts/PulseSymbols-Regular.ttf",
                            @"../Resources/fonts/PulseSymbols-Regular.ttf"]) {
        NSString *cand = [exe_dir stringByAppendingPathComponent:rel].stringByStandardizingPath;
        if ([fm isReadableFileAtPath:cand]) {
            return cand;
        }
    }
    return nil;
}

static bool bundled_symbols_registered = false;
static NSString *bundled_symbols_active_path = nil;

static void register_bundled_symbols(uint64_t host) {
    NSString *path = find_bundled_symbols_path();
    if (!path) {
        bundled_symbols_registered = false;
        bundled_symbols_active_path = nil;
        blood_mac_set_fallback_font(host, NULL, 0);
        return;
    }
    const char *fs = path.fileSystemRepresentation;
    if (!fs || !fs[0]) return;
    if (blood_mac_set_fallback_font(host, (const uint8_t *)fs, (uint64_t)strlen(fs))) {
        bundled_symbols_registered = true;
        bundled_symbols_active_path = path;
    } else {
        bundled_symbols_registered = false;
        bundled_symbols_active_path = nil;
        blood_mac_set_fallback_font(host, NULL, 0);
    }
}

int32_t pulse_mac_turkish(void) {
    @autoreleasepool {
        NSString *preferred = NSLocale.preferredLanguages.firstObject;
        if (!preferred) return 0;
        return [[[NSLocale alloc] initWithLocaleIdentifier:preferred].languageCode isEqualToString:@"tr"];
    }
}

static NSString *select_utf8_locale(NSString *candidate, BOOL (^available)(NSString *)) {
    for (NSString *name in @[candidate, @"en_US.UTF-8", @"UTF-8"]) {
        if (available(name)) return name;
    }
    return nil;
}

uint64_t pulse_mac_locale(char *out, uint64_t capacity) {
    @autoreleasepool {
        NSLocale *current = NSLocale.currentLocale;
        NSString *preferred = NSLocale.preferredLanguages.firstObject;
        NSLocale *language = preferred ? [[NSLocale alloc] initWithLocaleIdentifier:preferred] : current;
        NSString *candidate = [NSString stringWithFormat:@"%@_%@.UTF-8", language.languageCode, current.countryCode];
        NSString *selected = select_utf8_locale(candidate, ^BOOL(NSString *name) {
            const char *bytes = name.UTF8String;
            if (!bytes || strlen(bytes) > capacity) return NO;
            locale_t locale = newlocale(LC_ALL_MASK, bytes, NULL);
            if (!locale) return NO;
            freelocale(locale);
            return YES;
        });
        if (!selected) return capacity + 1;
        const char *bytes = selected.UTF8String;
        size_t length = strlen(bytes);
        memcpy(out, bytes, length);
        return length;
    }
}

#include <sys/resource.h>

#ifdef PULSE_MAC_SCENARIO
static uint64_t idle_passes = 0;
static uint64_t idle_causes_or = 0;
static uint64_t idle_cause_hits[16];
static uint64_t idle_min_wait = UINT64_MAX;
static uint64_t idle_max_wait = 0;
static uint64_t idle_last_wait = 0;
static uint64_t idle_ev_n = 0;
static uint64_t idle_ev_pane = 0;
static uint64_t idle_ev_api = 0;
static uint64_t idle_ev_tick = 0;
static uint64_t idle_ev_other = 0;
static uint64_t idle_cpu_start_us = 0;

static uint64_t process_cpu_us(void) {
    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru) != 0) return 0;
    uint64_t user = (uint64_t)ru.ru_utime.tv_sec * 1000000ULL + (uint64_t)ru.ru_utime.tv_usec;
    uint64_t sys = (uint64_t)ru.ru_stime.tv_sec * 1000000ULL + (uint64_t)ru.ru_stime.tv_usec;
    return user + sys;
}

static void idle_reset(void) {
    idle_passes = 0;
    idle_causes_or = 0;
    memset(idle_cause_hits, 0, sizeof(idle_cause_hits));
    idle_min_wait = UINT64_MAX;
    idle_max_wait = 0;
    idle_last_wait = 0;
    idle_ev_n = 0;
    idle_ev_pane = 0;
    idle_ev_api = 0;
    idle_ev_tick = 0;
    idle_ev_other = 0;
    idle_cpu_start_us = process_cpu_us();
}

void pulse_mac_idle_record(uint64_t wait_ms, uint64_t causes, uint64_t ev_n,
                           uint64_t ev_pane, uint64_t ev_api, uint64_t ev_tick, uint64_t ev_other) {
    idle_passes++;
    idle_causes_or |= causes;
    for (int i = 0; i < 16; i++) {
        if ((causes & (1ULL << i)) != 0) idle_cause_hits[i]++;
    }
    if (wait_ms < idle_min_wait) idle_min_wait = wait_ms;
    if (wait_ms > idle_max_wait) idle_max_wait = wait_ms;
    idle_last_wait = wait_ms;
    idle_ev_n += ev_n;
    idle_ev_pane += ev_pane;
    idle_ev_api += ev_api;
    idle_ev_tick += ev_tick;
    idle_ev_other += ev_other;
}
#else
void pulse_mac_idle_record(uint64_t wait_ms, uint64_t causes, uint64_t ev_n,
                           uint64_t ev_pane, uint64_t ev_api, uint64_t ev_tick, uint64_t ev_other) {
    (void)wait_ms; (void)causes; (void)ev_n;
    (void)ev_pane; (void)ev_api; (void)ev_tick; (void)ev_other;
}
#endif

static void titlebar_double_click(NSWindow *window, NSString *action) {
    if ([action isEqualToString:@"Minimize"]) {
        [window miniaturize:nil];
        return;
    }
    if ([action isEqualToString:@"Fill"]) {
        // Use AppKit's Window > Move & Resize > Fill action when available.
        SEL fill = NSSelectorFromString(@"_zoomFill:");
        if ([window respondsToSelector:fill] && [NSApp sendAction:fill to:window from:nil]) {
            return;
        }
    }
    if (!action || [action isEqualToString:@"Maximize"] || [action isEqualToString:@"Zoom"] ||
        [action isEqualToString:@"Fill"]) {
        [window performZoom:nil];
    }
}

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

@interface PulseVnodeWatch : NSObject
@property(nonatomic) int fd;
@property(nonatomic, strong) dispatch_source_t source;
@end

@implementation PulseVnodeWatch
@end

static NSMutableDictionary<NSString *, PulseVnodeWatch *> *watched_paths;
static int watch_write_fd = -1;
static NSEvent *bar_down;
static __weak NSWindow *drop_panel_window;
static uint64_t drop_panel_host = 0;
static uint64_t drop_width_pct = 90;
static uint64_t drop_height_pct = 50;
static bool drop_placed = false;
static NSRunningApplication *drop_prev_app;

static NSScreen *screen_at_pointer(void) {
    NSPoint mouse = NSEvent.mouseLocation;
    for (NSScreen *screen in NSScreen.screens) {
        if (NSPointInRect(mouse, screen.frame)) {
            return screen;
        }
    }
    return NSScreen.mainScreen ?: NSScreen.screens.firstObject;
}

static NSRect pulse_mac_panel_rect(NSRect visible, uint64_t width_pct, uint64_t height_pct) {
    if (width_pct < 30uLL) width_pct = 30uLL;
    if (width_pct > 100uLL) width_pct = 100uLL;
    if (height_pct < 20uLL) height_pct = 20uLL;
    if (height_pct > 100uLL) height_pct = 100uLL;
    CGFloat safe_w = floor(MAX(visible.size.width, 0.0));
    CGFloat safe_h = floor(MAX(visible.size.height, 0.0));
    CGFloat w = MIN(floor((safe_w * (CGFloat)width_pct + 50.0) / 100.0), safe_w);
    CGFloat h = MIN(floor((safe_h * (CGFloat)height_pct + 50.0) / 100.0), safe_h);
    CGFloat x = floor(visible.origin.x) + floor((safe_w - w) / 2.0);
    CGFloat y = floor(visible.origin.y) + safe_h - h;
    return NSMakeRect(x, y, w, h);
}

static bool pulse_mac_place_panel_on_screen(NSWindow *window, NSScreen *screen, uint64_t width_pct, uint64_t height_pct) {
    if (!window || !screen) {
        return false;
    }
    NSRect rect = pulse_mac_panel_rect(screen.visibleFrame, width_pct, height_pct);
    [window setFrame:rect display:NO];
    return true;
}

int32_t pulse_mac_is_iso_keyboard(void) {
    return KBGetLayoutType(LMGetKbdType()) == kKeyboardISO ? 1 : 0;
}

static bool pulse_mac_helper_exists(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    if (![bundle.bundleURL.pathExtension isEqualToString:@"app"]) {
        return false;
    }
    NSURL *helper = [bundle.bundleURL URLByAppendingPathComponent:@"Contents/Library/LoginItems/PulseDrop.app"];
    return [NSFileManager.defaultManager fileExistsAtPath:helper.path];
}

int32_t pulse_mac_is_drop_bundle(void) {
    @autoreleasepool {
        return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"io.github.dethrandir.pulse.drop"];
    }
}

int32_t pulse_mac_should_start_drop_helper(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"io.github.dethrandir.pulse"] ||
            !pulse_mac_helper_exists()) {
            return 0;
        }
#ifdef PULSE_MAC_SCENARIO
        if (NSProcessInfo.processInfo.environment[@"PULSE_MAC_SCENARIO"]) {
            return 0;
        }
#endif
        return 1;
    }
}

int32_t pulse_mac_autostart(int32_t action) {
    @autoreleasepool {
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"io.github.dethrandir.pulse.drop"]) {
            return 4;
        }
        if (!pulse_mac_helper_exists()) {
            return 3;
        }
        SMAppService *service = [SMAppService loginItemServiceWithIdentifier:@"io.github.dethrandir.pulse.drop"];
        NSError *error = nil;
        if (action == 1) {
            if (![service registerAndReturnError:&error]) {
                if (error && service.status != SMAppServiceStatusRequiresApproval) {
                    fprintf(stderr, "pulse: autostart register failed: %s\n", error.localizedDescription.UTF8String);
                    return -1;
                }
            }
        } else if (action == 2) {
            SMAppServiceStatus current = service.status;
            if (current == SMAppServiceStatusNotRegistered || current == SMAppServiceStatusNotFound) {
                return 0;
            }
            if (![service unregisterAndReturnError:&error]) {
                if (error && service.status != SMAppServiceStatusNotRegistered &&
                    service.status != SMAppServiceStatusNotFound) {
                    fprintf(stderr, "pulse: autostart unregister failed: %s\n", error.localizedDescription.UTF8String);
                    return -1;
                }
            }
        }
        switch (service.status) {
        case SMAppServiceStatusNotRegistered:
        case SMAppServiceStatusNotFound:
            // An embedded helper that has never been registered reports NotFound before first use.
            return 0;
        case SMAppServiceStatusEnabled:
            return 1;
        case SMAppServiceStatusRequiresApproval:
            return 2;
        default:
            return 3;
        }
    }
}

uint64_t pulse_mac_key_label(uint32_t vk, uint8_t *out, uint64_t capacity) {
    @autoreleasepool {
        TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
        if (!source) {
            return 0;
        }
        CFDataRef layout_data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
        if (!layout_data) {
            CFRelease(source);
            return 0;
        }
        const UCKeyboardLayout *layout = (const UCKeyboardLayout *)CFDataGetBytePtr(layout_data);
        UInt32 dead_keys = 0;
        UniChar chars[8];
        UniCharCount length = 0;
        OSStatus status = UCKeyTranslate(layout, (UInt16)vk, kUCKeyActionDisplay, 0,
                                         LMGetKbdType(), kUCKeyTranslateNoDeadKeysBit,
                                         &dead_keys, 8, &length, chars);
        CFRelease(source);
        if (status != noErr || length == 0) {
            return 0;
        }
        NSString *text = [NSString stringWithCharacters:chars length:length];
        NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
        if (!utf8 || utf8.length == 0) {
            return 0;
        }
        if (utf8.length <= capacity) {
            [utf8 getBytes:out length:utf8.length];
        }
        return utf8.length;
    }
}

int32_t pulse_mac_watch_start(void) {
    int fds[2];
    if (pipe(fds) < 0) {
        return -1;
    }
    for (int i = 0; i < 2; i++) {
        if (fcntl(fds[i], F_SETFD, FD_CLOEXEC) < 0 || fcntl(fds[i], F_SETFL, O_NONBLOCK) < 0) {
            close(fds[0]);
            close(fds[1]);
            return -1;
        }
    }
    watched_paths = [NSMutableDictionary new];
    watch_write_fd = fds[1];
    return fds[0];
}

int32_t pulse_mac_watch_add(const char *path) {
    @autoreleasepool {
        int fd = open(path, O_EVTONLY | O_CLOEXEC);
        if (fd < 0) {
            return -1;
        }
        struct stat info;
        if (fstat(fd, &info) != 0) {
            close(fd);
            return -1;
        }
        NSString *name = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)];
        PulseVnodeWatch *existing = watched_paths[name];
        if (existing) {
            struct stat old;
            if (fstat(existing.fd, &old) == 0 && old.st_dev == info.st_dev && old.st_ino == info.st_ino) {
                close(fd);
                return 0;
            }
        }

        // Dispatch subscribes to kqueue vnode events. A pipe feeds the window's regular FD wake.
        unsigned long mask = DISPATCH_VNODE_WRITE | DISPATCH_VNODE_EXTEND | DISPATCH_VNODE_ATTRIB |
            DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_REVOKE;
        dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE,
            (uintptr_t)fd, mask, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
        if (!source) {
            close(fd);
            return -1;
        }
        int notify = watch_write_fd;
        dispatch_source_set_event_handler(source, ^{
            const char byte = 1;
            // A full pipe already has a pending wake.
            while (write(notify, &byte, 1) < 0 && errno == EINTR) {}
        });
        dispatch_source_set_cancel_handler(source, ^{ close(fd); });
        if (existing) {
            dispatch_source_cancel(existing.source);
        }
        PulseVnodeWatch *watch = [PulseVnodeWatch new];
        watch.fd = fd;
        watch.source = source;
        watched_paths[name] = watch;
        dispatch_activate(source);
        return 0;
    }
}

uint64_t pulse_mac_frame(uint64_t host, uint64_t op, uint64_t arg) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
        if (!window) {
            return 0;
        }
        bool is_panel = [window isKindOfClass:[NSPanel class]];
        bool fullscreen = !is_panel && (window.styleMask & NSWindowStyleMaskFullScreen) != 0;
        switch (op) {
        case 1: {
            register_bundled_symbols(host);
            // Pulse handles Command-W on the focused pane. The red button still closes the window.
            for (NSMenuItem *item in NSApp.windowsMenu.itemArray) {
                if (item.action == @selector(performClose:) && [item.keyEquivalent isEqualToString:@"w"]) {
                    item.keyEquivalent = @"";
                }
            }
            if (is_panel) {
                window.hasShadow = NO;
                window.animationBehavior = NSWindowAnimationBehaviorNone;
                // Hide the opaque backing subview created by the host shell so slide animation stays see-through.
                for (NSView *sub in window.contentView.subviews) {
                    if ([sub isMemberOfClass:[NSView class]]) {
                        sub.hidden = YES;
                    }
                }
                if (NSApp.activationPolicy == NSApplicationActivationPolicyRegular) {
                    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
                }
                drop_panel_window = window;
                drop_panel_host = host;
                [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidChangeScreenParametersNotification
                    object:NSApp queue:nil usingBlock:^(NSNotification *note) {
                        NSWindow *panel = drop_panel_window;
                        if (!panel || !drop_placed || !panel.isVisible) {
                            return;
                        }
                        NSScreen *screen = panel.screen;
                        if (!screen || ![NSScreen.screens containsObject:screen]) {
                            screen = screen_at_pointer();
                        }
                        if (pulse_mac_place_panel_on_screen(panel, screen, drop_width_pct, drop_height_pct)) {
                            blood_ui_post_event(drop_panel_host, 1, 0, 0, 0);
                        }
                    }];
                [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidChangeScreenNotification
                    object:window queue:nil usingBlock:^(NSNotification *note) {
                        NSWindow *panel = drop_panel_window;
                        if (panel && drop_placed && panel.screen &&
                            !NSContainsRect(panel.screen.visibleFrame, panel.frame)) {
                            pulse_mac_place_panel_on_screen(panel, panel.screen, drop_width_pct, drop_height_pct);
                        }
                        blood_ui_post_event(host, 1, 0, 0, 0);
                    }];
            } else {
                window.titleVisibility = NSWindowTitleHidden;
                window.titlebarAppearsTransparent = YES;
                window.movableByWindowBackground = NO;
                __weak NSWindow *target = window;
                [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown
                    handler:^NSEvent *(NSEvent *event) {
                        if (target && event.window == target) {
                            bar_down = event;
                        }
                        return event;
                    }];
                [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidChangeScreenNotification
                    object:window queue:nil usingBlock:^(NSNotification *note) {
                        blood_ui_post_event(host, 1, 0, 0, 0);
                    }];
            }
#ifdef PULSE_MAC_SCENARIO
            scenario_start(host, window);
#endif
            return 1;
        }
        case 7: {
            if (!is_panel) {
                return 0;
            }
            drop_width_pct = (arg >> 16) & 0xFFFFuLL;
            drop_height_pct = arg & 0xFFFFuLL;
            NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
            if (front && front.processIdentifier > 0 && front.processIdentifier != getpid() &&
                ![front.bundleIdentifier isEqualToString:@"com.apple.loginwindow"]) {
                drop_prev_app = front;
            }
            drop_placed = pulse_mac_place_panel_on_screen(window, screen_at_pointer(), drop_width_pct, drop_height_pct);
            return drop_placed ? 1 : 0;
        }
        case 11: {
            NSRunningApplication *prev = drop_prev_app;
            drop_prev_app = nil;
            if (arg == 1 && prev && !prev.terminated && !prev.isActive) {
                if (NSApp.isActive) {
                    if (@available(macOS 14.0, *)) {
                        if ([NSApp respondsToSelector:@selector(yieldActivationToApplication:)]) {
                            [NSApp yieldActivationToApplication:prev];
                        }
                    }
                }
                [prev activateWithOptions:0];
            }
            return 1;
        }
        case 10:
            blood_mac_terminal_option_policy(host, arg);
            return 1;
        case 6:
            return fullscreen ? 1 : 0;
        case 8: {
            if (is_panel) {
                return 0;
            }
            CGFloat right = 0;
            for (NSNumber *kind in @[@(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton)]) {
                NSButton *button = [window standardWindowButton:kind.unsignedIntegerValue];
                button.hidden = !arg;
                right = MAX(right, NSMaxX([button convertRect:button.bounds toView:nil]));
            }
            return fullscreen ? 0 : (uint64_t)ceil(right + 8);
        }
        case 9: {
            if (is_panel) {
                return 0;
            }
            NSEvent *event = bar_down;
            bar_down = nil;
            if (fullscreen || !event || event.window != window) {
                return 0;
            }
            if (event.clickCount == 2) {
                NSString *action = [[NSUserDefaults standardUserDefaults] stringForKey:@"AppleActionOnDoubleClick"];
                titlebar_double_click(window, action);
            } else if ((NSEvent.pressedMouseButtons & 1) != 0) {
                [window performWindowDragWithEvent:event];
            }
            return 1;
        }
        default:
            return 0;
        }
    }
}
