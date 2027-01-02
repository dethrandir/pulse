// Compiled only by the native window scenario build.
extern uint64_t blood_ui_screenshot(uint64_t host, const uint8_t *path, uint64_t path_len);
uint64_t pulse_mac_key_label(uint32_t vk, uint8_t *out, uint64_t capacity);
int32_t pulse_mac_autostart(int32_t action);
int32_t pulse_mac_should_start_drop_helper(void);

static EventHotKeyRef scenario_conflict_hk = NULL;

static void scenario_step(uint64_t host, NSWindow *window, NSArray<NSString *> *lines, NSUInteger index) {
    if (index == lines.count) {
        if ([window isKindOfClass:[NSPanel class]]) {
            blood_ui_post_event(host, 10, 0, 0, 0);
        } else {
            [window performClose:nil];
        }
        return;
    }
    NSString *line = lines[index];
    NSArray<NSString *> *fields = [line componentsSeparatedByString:@" "];
    NSString *command = fields[0];
    int64_t delay = 100 * NSEC_PER_MSEC;
    if ([command isEqualToString:@"wait"] && fields.count == 2) {
        delay = fields[1].integerValue * NSEC_PER_MSEC;
    } else if ([command isEqualToString:@"event"] && fields.count == 5) {
        blood_ui_post_event(host, fields[1].integerValue, fields[2].integerValue,
                            fields[3].integerValue, fields[4].integerValue);
    } else if ([command isEqualToString:@"native-key"] && fields.count == 5) {
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:(NSEventModifierFlags)fields[1].longLongValue
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
            context:nil characters:fields[3] charactersIgnoringModifiers:fields[4]
            isARepeat:NO keyCode:(unsigned short)fields[2].intValue];
        [NSApp postEvent:key atStart:NO];
    } else if ([command isEqualToString:@"clipboard"] && line.length > 10) {
        NSPasteboard *clipboard = NSPasteboard.generalPasteboard;
        [clipboard clearContents];
        [clipboard setString:[line substringFromIndex:10] forType:NSPasteboardTypeString];
    } else if ([command isEqualToString:@"text"] && line.length > 5) {
        NSData *scalars = [[line substringFromIndex:5] dataUsingEncoding:NSUTF32LittleEndianStringEncoding];
        const uint32_t *codes = scalars.bytes;
        for (NSUInteger i = 0; i < scalars.length / sizeof(*codes); i++) {
            blood_ui_post_event(host, 8, 0, 0, codes[i]);
        }
    } else if ([command isEqualToString:@"resize"] && fields.count == 3) {
        [window setContentSize:NSMakeSize(MAX(window.contentMinSize.width, fields[1].doubleValue),
                                         MAX(window.contentMinSize.height, fields[2].doubleValue))];
    } else if ([command isEqualToString:@"titlebar-action"] && fields.count == 2) {
        titlebar_double_click(window, fields[1]);
    } else if ([command isEqualToString:@"fullscreen"] && fields.count == 1) {
        [window toggleFullScreen:nil];
    } else if ([command isEqualToString:@"shot"] && fields.count == 2) {
        const char *path = fields[1].fileSystemRepresentation;
        if (!blood_ui_screenshot(host, (const uint8_t *)path, strlen(path))) {
            fprintf(stderr, "Scenario screenshot failed: %s\n", path);
            exit(EXIT_FAILURE);
        }
        NSRect frame = window.frame;
        fprintf(stderr, "%s window=%.0f,%.0f %.0fx%.0f screen_hz=%ld fullscreen=%d",
                path, frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                (long)window.screen.maximumFramesPerSecond, !!(window.styleMask & NSWindowStyleMaskFullScreen));
        for (NSNumber *kind in @[@(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton)]) {
            NSButton *button = [window standardWindowButton:kind.unsignedIntegerValue];
            NSRect rect = [button convertRect:button.bounds toView:nil];
            fprintf(stderr, " button=%.0f,%.0f %.0fx%.0f hidden=%d",
                    rect.origin.x, frame.size.height - NSMaxY(rect), rect.size.width, rect.size.height, button.isHidden);
        }
        fputc('\n', stderr);
    } else if ([command isEqualToString:@"config"] && fields.count == 3) {
        NSString *path = [NSProcessInfo processInfo].environment[@"PULSE_SCENARIO_CONFIG"];
        NSString *toml = [NSString stringWithFormat:@"always_show_bar = %@\nborder = %@\n", fields[1], fields[2]];
        if (!path || ![toml writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]) {
            fprintf(stderr, "Scenario settings write failed\n");
            exit(EXIT_FAILURE);
        }
    } else if ([command isEqualToString:@"drop-config"] && fields.count >= 3) {
        NSString *path = [NSProcessInfo processInfo].environment[@"PULSE_SCENARIO_CONFIG"];
        NSString *hotkey = fields.count >= 4 ? fields[3] : @"ctrl+`";
        if ([hotkey isEqualToString:@"EMPTY"]) hotkey = @"";
        NSString *toml = [NSString stringWithFormat:
            @"always_show_bar = true\nborder = true\n[drop_down]\nenabled = true\nwidth = %@\nheight = %@\nhotkey = \"%@\"\n",
            fields[1], fields[2], hotkey];
        if (!path || ![toml writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]) {
            fprintf(stderr, "Scenario drop settings write failed\n");
            exit(EXIT_FAILURE);
        }
    } else if ([command isEqualToString:@"drop-info"] && fields.count == 2) {
        NSRect f = window.frame;
        NSScreen *scr = window.screen ?: NSScreen.mainScreen;
        NSRect vf = scr ? scr.visibleFrame : NSZeroRect;
        NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
        bool bg_hidden = YES;
        for (NSView *sub in window.contentView.subviews) {
            if ([sub isMemberOfClass:[NSView class]]) bg_hidden = sub.isHidden;
        }
        fprintf(stderr,
                "drop-info label=%s bundle=%s policy=%ld visible=%d key=%d shadow=%d bg_hidden=%d "
                "frame=%.0f,%.0f,%.0f,%.0f visibleFrame=%.0f,%.0f,%.0f,%.0f topGap=%.1f "
                "frontPid=%d frontBundle=%s\n",
                fields[1].UTF8String,
                NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "(none)",
                (long)NSApp.activationPolicy,
                window.isVisible,
                window.isKeyWindow,
                window.hasShadow,
                bg_hidden,
                f.origin.x, f.origin.y, f.size.width, f.size.height,
                vf.origin.x, vf.origin.y, vf.size.width, vf.size.height,
                scr ? NSMaxY(vf) - NSMaxY(f) : -999.0,
                front ? (int)front.processIdentifier : 0,
                front.bundleIdentifier.UTF8String ?: "(none)");
        fflush(stderr);
    } else if ([command isEqualToString:@"hotkey-conflict-lock"] && fields.count == 3) {
        if (scenario_conflict_hk) {
            UnregisterEventHotKey(scenario_conflict_hk);
            scenario_conflict_hk = NULL;
        }
        UInt32 vk = (UInt32)fields[1].intValue;
        uint32_t mods = (uint32_t)fields[2].intValue;
        UInt32 carbon = 0;
        if (mods & 1u) carbon |= cmdKey;
        if (mods & 2u) carbon |= shiftKey;
        if (mods & 4u) carbon |= optionKey;
        if (mods & 8u) carbon |= controlKey;
        EventHotKeyID hk = { .signature = 0x54737443u, .id = 999u };
        OSStatus st = RegisterEventHotKey(vk, carbon, hk, GetApplicationEventTarget(), 0, &scenario_conflict_hk);
        fprintf(stderr, "conflict-lock vk=%u mods=%u status=%d\n", (unsigned)vk, (unsigned)mods, (int)st);
        fflush(stderr);
    } else if ([command isEqualToString:@"hotkey-conflict-unlock"]) {
        if (scenario_conflict_hk) {
            UnregisterEventHotKey(scenario_conflict_hk);
            scenario_conflict_hk = NULL;
        }
        fprintf(stderr, "conflict-unlock\n");
        fflush(stderr);
    } else if ([command isEqualToString:@"hotkey-event"] && fields.count == 2) {
        blood_ui_post_event(host, 11, 0, fields[1].integerValue, 0);
    } else if ([command isEqualToString:@"drop-status"] && fields.count == 2) {
        NSString *path = [NSProcessInfo processInfo].environment[@"PULSE_SCENARIO_STATUS"];
        NSString *text = path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] : nil;
        NSString *clean = text ? [text stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet] : @"(missing)";
        fprintf(stderr, "hotkey-status label=%s %s\n", fields[1].UTF8String, clean.UTF8String);
        fflush(stderr);
    } else if ([command isEqualToString:@"drop-key-label"] && fields.count == 2) {
        uint8_t buf[32] = {0};
        uint64_t n = pulse_mac_key_label((uint32_t)fields[1].intValue, buf, sizeof(buf) - 1);
        UInt8 kbd_type = LMGetKbdType();
        OSType layout_type = KBGetLayoutType(kbd_type);
        fprintf(stderr, "key-label vk=%d kbdType=%u layoutType=%u iso=%d text=%.*s\n",
                fields[1].intValue, (unsigned)kbd_type, (unsigned)layout_type,
                layout_type == kKeyboardISO ? 1 : 0,
                (int)(n <= sizeof(buf) - 1 ? n : 0), (const char *)buf);
        fflush(stderr);
    } else if ([command isEqualToString:@"autostart-info"]) {
        NSString *bundlePath = NSBundle.mainBundle.bundleURL.path ?: @"(none)";
        NSString *ext = NSBundle.mainBundle.bundleURL.pathExtension ?: @"(none)";
        NSString *bundleId = NSBundle.mainBundle.bundleIdentifier ?: @"(none)";
        SMAppService *service = [SMAppService loginItemServiceWithIdentifier:@"io.github.dethrandir.pulse.drop"];
        fprintf(stderr, "autostart-info bundlePath=%s ext=%s bundleId=%s rawStatus=%ld pulseCode=%d\n",
                bundlePath.UTF8String, ext.UTF8String, bundleId.UTF8String,
                (long)service.status, (int)pulse_mac_autostart(0));
        fflush(stderr);
    } else if ([command isEqualToString:@"helper-info"]) {
        fprintf(stderr, "helper-info should_start=%d bundlePath=%s exePath=%s home=%s tmpdir=%s\n",
                (int)pulse_mac_should_start_drop_helper(),
                NSBundle.mainBundle.bundleURL.path.UTF8String ?: "(none)",
                NSBundle.mainBundle.executablePath.UTF8String ?: "(none)",
                getenv("HOME") ?: "(unset)",
                getenv("TMPDIR") ?: "(unset)");
        fflush(stderr);
    } else if ([command isEqualToString:@"drop-shot"] && fields.count == 2) {
        const char *path = fields[1].fileSystemRepresentation;
        if (!blood_ui_screenshot(host, (const uint8_t *)path, strlen(path))) {
            fprintf(stderr, "Scenario screenshot failed: %s\n", path);
            exit(EXIT_FAILURE);
        }
        NSRect f = window.frame;
        NSScreen *scr = window.screen ?: NSScreen.mainScreen;
        NSRect vf = scr ? scr.visibleFrame : NSZeroRect;
        fprintf(stderr, "drop-shot %s frame=%.0f,%.0f,%.0f,%.0f visibleFrame=%.0f,%.0f,%.0f,%.0f topGap=%.1f\n",
                path, f.origin.x, f.origin.y, f.size.width, f.size.height,
                vf.origin.x, vf.origin.y, vf.size.width, vf.size.height,
                scr ? NSMaxY(vf) - NSMaxY(f) : -999.0);
        fflush(stderr);
    } else if ([command isEqualToString:@"idle-reset"]) {
        idle_reset();
    } else if ([command isEqualToString:@"idle-dump"] && fields.count == 2) {
        uint64_t cpu_us = process_cpu_us() - idle_cpu_start_us;
        fprintf(stderr,
                "idle-stats label=%s cpu_ms=%.2f passes=%llu min_wait=%llu max_wait=%llu last_wait=%llu "
                "causes=0x%llx restless=%llu timed=%llu leaving=%llu api_w=%llu ctl_w=%llu hk_w=%llu "
                "alerts_w=%llu moving=%llu wake_none=%llu drop_due=%llu hidden=%llu dirty=%llu "
                "ev_n=%llu ev_pane=%llu ev_api=%llu ev_tick=%llu ev_other=%llu\n",
                fields[1].UTF8String, (double)cpu_us / 1000.0,
                (unsigned long long)idle_passes,
                (unsigned long long)(idle_min_wait == UINT64_MAX ? 0 : idle_min_wait),
                (unsigned long long)idle_max_wait,
                (unsigned long long)idle_last_wait,
                (unsigned long long)idle_causes_or,
                (unsigned long long)idle_cause_hits[0],
                (unsigned long long)idle_cause_hits[1],
                (unsigned long long)idle_cause_hits[2],
                (unsigned long long)idle_cause_hits[3],
                (unsigned long long)idle_cause_hits[4],
                (unsigned long long)idle_cause_hits[5],
                (unsigned long long)idle_cause_hits[6],
                (unsigned long long)idle_cause_hits[7],
                (unsigned long long)idle_cause_hits[8],
                (unsigned long long)idle_cause_hits[9],
                (unsigned long long)idle_cause_hits[10],
                (unsigned long long)idle_cause_hits[11],
                (unsigned long long)idle_ev_n,
                (unsigned long long)idle_ev_pane,
                (unsigned long long)idle_ev_api,
                (unsigned long long)idle_ev_tick,
                (unsigned long long)idle_ev_other);
        fflush(stderr);
    } else if ([command isEqualToString:@"hide-window"]) {
        [window orderOut:nil];
    } else if ([command isEqualToString:@"quit"]) {
        if (scenario_conflict_hk) {
            UnregisterEventHotKey(scenario_conflict_hk);
            scenario_conflict_hk = NULL;
        }
        blood_ui_post_event(host, 10, 0, 0, 0);
        return;
    } else if (command.length && ![command hasPrefix:@"#"]) {
        fprintf(stderr, "Unknown scenario step: %s\n", line.UTF8String);
        exit(EXIT_FAILURE);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
        scenario_step(host, window, lines, index + 1);
    });
}

static void scenario_start(uint64_t host, NSWindow *window) {
    NSString *path = [NSProcessInfo processInfo].environment[@"PULSE_MAC_SCENARIO"];
    if (!path) {
        return;
    }
    NSString *preferred = @"tr_TR.UTF-8";
    NSString *first = select_utf8_locale(preferred, ^BOOL(NSString *name) { return YES; });
    NSString *fallback = select_utf8_locale(preferred, ^BOOL(NSString *name) {
        return [name isEqualToString:@"en_US.UTF-8"];
    });
    NSString *generic = select_utf8_locale(preferred, ^BOOL(NSString *name) {
        return [name isEqualToString:@"UTF-8"];
    });
    NSString *none = select_utf8_locale(preferred, ^BOOL(NSString *name) { return NO; });
    if (![first isEqualToString:preferred] || ![fallback isEqualToString:@"en_US.UTF-8"] ||
        ![generic isEqualToString:@"UTF-8"] || none) {
        fprintf(stderr, "UTF-8 locale selection failed\n");
        exit(EXIT_FAILURE);
    }
    NSString *source = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (!source) {
        fprintf(stderr, "Cannot read native window scenario\n");
        exit(EXIT_FAILURE);
    }
    NSArray<NSString *> *lines = [source componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        scenario_step(host, window, lines, 0);
    });
}
