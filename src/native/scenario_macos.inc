// Compiled only by the native window scenario build.
extern uint64_t blood_ui_screenshot(uint64_t host, const uint8_t *path, uint64_t path_len);

static void scenario_step(uint64_t host, NSWindow *window, NSArray<NSString *> *lines, NSUInteger index) {
    if (index == lines.count) {
        [window performClose:nil];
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
