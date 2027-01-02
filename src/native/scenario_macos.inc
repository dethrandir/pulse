// Compiled only by the native window scenario build.
extern uint64_t blood_ui_screenshot(uint64_t host, const uint8_t *path, uint64_t path_len);
uint64_t pulse_mac_key_label(uint32_t vk, uint8_t *out, uint64_t capacity);
int32_t pulse_mac_autostart(int32_t action);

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
    } else if ([command isEqualToString:@"font-config"] && fields.count == 3) {
        NSString *path = [NSProcessInfo processInfo].environment[@"PULSE_SCENARIO_CONFIG"];
        NSString *toml = [NSString stringWithFormat:@"always_show_bar = true\nborder = true\nfont = \"%@\"\nfont_size = %@\n",
            fields[1], fields[2]];
        if (!path || ![toml writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]) {
            fprintf(stderr, "Scenario font settings write failed\n");
            exit(EXIT_FAILURE);
        }
    } else if ([command isEqualToString:@"symbols-check"] && fields.count == 2) {
        NSString *label = fields[1];
        NSString *active = bundled_symbols_active_path ?: @"(none)";
        fprintf(stderr, "sym-state label=%s registered=%d bundle=%s path=%s\n",
                label.UTF8String, bundled_symbols_registered ? 1 : 0,
                NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "(none)",
                active.UTF8String);
        CTFontRef base = CTFontCreateWithName(CFSTR("Menlo"), 14.0, NULL);
        CTFontRef font = base;
        if (bundled_symbols_registered && bundled_symbols_active_path) {
            NSDictionary *fbAttrs = @{ (__bridge NSString *)kCTFontNameAttribute: @"PulseSymbols-Regular" };
            CTFontDescriptorRef fbDesc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)fbAttrs);
            CFArrayRef existing = CTFontCopyDefaultCascadeListForLanguages(base, NULL);
            CFIndex cnt = existing ? CFArrayGetCount(existing) : 0;
            CFMutableArrayRef cascade = CFArrayCreateMutable(NULL, cnt + 1, &kCFTypeArrayCallBacks);
            if (fbDesc) CFArrayAppendValue(cascade, fbDesc);
            for (CFIndex i = 0; i < cnt; i++) {
                CFArrayAppendValue(cascade, CFArrayGetValueAtIndex(existing, i));
            }
            if (existing) CFRelease(existing);
            if (fbDesc) CFRelease(fbDesc);
            NSDictionary *attrs = @{ (__bridge NSString *)kCTFontCascadeListAttribute: (__bridge NSArray *)cascade };
            CTFontDescriptorRef desc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs);
            CFRelease(cascade);
            font = CTFontCreateCopyWithAttributes(base, 14.0, NULL, desc);
            CFRelease(desc);
        }
        // Check bundled font is not registered in user/system font folders.
        CFArrayRef urls = CTFontManagerCopyAvailableFontURLs();
        if (urls) {
            for (CFIndex i = 0; i < CFArrayGetCount(urls); i++) {
                NSURL *u = (__bridge NSURL *)CFArrayGetValueAtIndex(urls, i);
                if ([u.lastPathComponent isEqualToString:@"PulseSymbols-Regular.ttf"]) {
                    fprintf(stderr, "sym-url label=%s url=%s\n", label.UTF8String, u.path.UTF8String);
                }
            }
            CFRelease(urls);
        }
        struct SymCase { const char *kind; const char *set; uint32_t cp; };
        static const struct SymCase cases[] = {
            // One sample from every included set
            { "inc", "pomicons", 0xE000 },
            { "inc", "powerline", 0xE0A0 },
            { "inc", "powerline-sep", 0xE0B0 },
            { "inc", "powerline-extra", 0xE0B4 },
            { "inc", "powerline-extra-slant", 0xE0B8 },
            { "inc", "fa-ext", 0xE200 },
            { "inc", "weather", 0xE300 },
            { "inc", "seti-custom", 0xE5FA },
            { "inc", "devicons", 0xE700 },
            { "inc", "codicons", 0xEA60 },
            { "inc", "fa", 0xED00 },
            { "inc", "progress", 0xEE00 },
            { "inc", "octicons", 0xF400 },
            { "inc", "mdi", 0xF0001 },
            // Realistic Powerlevel10k prompt symbols
            { "p10k", "fa-apple", 0xF179 },
            { "p10k", "fa-folder", 0xF07B },
            { "p10k", "pl-branch", 0xE0A0 },
            { "p10k", "fa-code-fork", 0xF126 },
            { "p10k", "fa-clock", 0xF017 },
            { "p10k", "pl-right-arrow", 0xE0B0 },
            { "p10k", "pl-left-arrow", 0xE0B2 },
            { "p10k", "ple-right-round", 0xE0B4 },
            { "p10k", "ple-left-round", 0xE0B6 },
            { "p10k", "ple-flame", 0xE0C0 },
            // Negative checks: must NOT resolve to PulseSymbols-Regular
            { "neg", "ascii-A", 0x0041 },
            { "neg", "latin-s-cedilla", 0x015F },
            { "neg", "emoji-grin", 0x1F600 },
            { "neg", "cjk-zhong", 0x4E2D },
            { "neg", "box-horiz", 0x2500 },
            { "neg", "braille-dot1", 0x2801 },
            { "neg", "nonpua-heart", 0x2665 },
            { "neg", "nonpua-zap", 0x26A1 },
            { "neg", "nonpua-trigram", 0x2630 },
            { "neg", "nonpua-angle", 0x276C },
            { "neg", "nonpua-power", 0x23FB },
            { "neg", "nonpua-circle", 0x2B58 },
            { "neg", "excl-fontlogo-apple", 0xF302 },
            { "neg", "excl-fontlogo-arch", 0xF303 },
            { "neg", "excl-fontlogo-ubuntu", 0xF31B },
        };
        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            uint32_t cp = cases[i].cp;
            UniChar u16[2];
            CFIndex n = 1;
            if (cp <= 0xFFFFu) {
                u16[0] = (UniChar)cp;
            } else {
                uint32_t v = cp - 0x10000u;
                u16[0] = (UniChar)(0xD800u | (v >> 10));
                u16[1] = (UniChar)(0xDC00u | (v & 0x3FFu));
                n = 2;
            }
            CFStringRef s = CFStringCreateWithCharacters(NULL, u16, n);
            CTFontRef resolved = s ? CTFontCreateForString(font, s, CFRangeMake(0, n)) : NULL;
            if (s) CFRelease(s);
            CGGlyph glyphs[2] = { 0, 0 };
            bool has = resolved && CTFontGetGlyphsForCharacters(resolved, u16, glyphs, n) && glyphs[0] != 0;
            NSString *ps = resolved ? CFBridgingRelease(CTFontCopyPostScriptName(resolved)) : @"(null)";
            if (resolved) CFRelease(resolved);
            fprintf(stderr, "sym-check label=%s kind=%s set=%s cp=U+%04X glyph=%u font=%s\n",
                    label.UTF8String, cases[i].kind, cases[i].set, (unsigned)cp,
                    (unsigned)(has ? glyphs[0] : 0), ps.UTF8String ?: "(null)");
        }
        // Optional user Nerd Font precedence test.
        NSString *userFontPath = [NSProcessInfo processInfo].environment[@"PULSE_TEST_USER_FONT"];
        if (userFontPath && userFontPath.length > 0 && bundled_symbols_registered) {
            NSURL *uUrl = [NSURL fileURLWithPath:userFontPath];
            CFErrorRef uErr = NULL;
            BOOL okReg = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)uUrl, kCTFontManagerScopeProcess, &uErr);
            if (!okReg && uErr) {
                okReg = (CFErrorGetCode(uErr) == kCTFontManagerErrorAlreadyRegistered);
            }
            if (uErr) CFRelease(uErr);
            CFArrayRef uDescs = CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)uUrl);
            if (okReg && uDescs && CFArrayGetCount(uDescs) > 0) {
                CTFontDescriptorRef uDesc = (CTFontDescriptorRef)CFArrayGetValueAtIndex(uDescs, 0);
                CTFontRef uBase = CTFontCreateWithFontDescriptor(uDesc, 14.0, NULL);
                NSDictionary *fbAttrs = @{ (__bridge NSString *)kCTFontNameAttribute: @"PulseSymbols-Regular" };
                CTFontDescriptorRef fbDesc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)fbAttrs);
                NSDictionary *attrs = @{ (__bridge NSString *)kCTFontCascadeListAttribute: @[(__bridge id)fbDesc] };
                CTFontDescriptorRef cDesc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs);
                CTFontRef uFont = CTFontCreateCopyWithAttributes(uBase, 14.0, NULL, cDesc);
                CFRelease(cDesc);
                CFRelease(fbDesc);
                CFRelease(uBase);
                UniChar ch = 0xE0A0;
                CTFontRef r1 = CTFontCreateForString(uFont, CFSTR("\uE0A0"), CFRangeMake(0, 1));
                CGGlyph g1[1] = { 0 };
                bool h1 = r1 && CTFontGetGlyphsForCharacters(r1, &ch, g1, 1) && g1[0] != 0;
                NSString *ps1 = r1 ? CFBridgingRelease(CTFontCopyPostScriptName(r1)) : @"(null)";
                if (r1) CFRelease(r1);
                fprintf(stderr, "sym-user-pref label=%s cp=U+E0A0 glyph=%u font=%s\n",
                        label.UTF8String, (unsigned)(h1 ? g1[0] : 0), ps1.UTF8String ?: "(null)");
                CFRelease(uFont);
            }
            if (uDescs) CFRelease(uDescs);
        }
        if (font != base) CFRelease(font);
        CFRelease(base);
        fflush(stderr);
    } else if ([command isEqualToString:@"symbols-render"] && fields.count == 4) {
        NSString *outPath = fields[1];
        CGFloat scale = (CGFloat)fields[2].doubleValue;
        CGFloat pt = (CGFloat)fields[3].doubleValue;
        if (scale < 1.0) scale = 1.0;
        if (pt < 8.0) pt = 14.0;
        CTFontRef base = CTFontCreateWithName(CFSTR("Menlo"), pt, NULL);
        CTFontRef font = base;
        if (bundled_symbols_registered && bundled_symbols_active_path) {
            NSDictionary *fbAttrs = @{ (__bridge NSString *)kCTFontNameAttribute: @"PulseSymbols-Regular" };
            CTFontDescriptorRef fbDesc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)fbAttrs);
            CFArrayRef existing = CTFontCopyDefaultCascadeListForLanguages(base, NULL);
            CFIndex cnt = existing ? CFArrayGetCount(existing) : 0;
            CFMutableArrayRef cascade = CFArrayCreateMutable(NULL, cnt + 1, &kCFTypeArrayCallBacks);
            if (fbDesc) CFArrayAppendValue(cascade, fbDesc);
            for (CFIndex i = 0; i < cnt; i++) {
                CFArrayAppendValue(cascade, CFArrayGetValueAtIndex(existing, i));
            }
            if (existing) CFRelease(existing);
            if (fbDesc) CFRelease(fbDesc);
            NSDictionary *attrs = @{ (__bridge NSString *)kCTFontCascadeListAttribute: (__bridge NSArray *)cascade };
            CTFontDescriptorRef desc = CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs);
            CFRelease(cascade);
            font = CTFontCreateCopyWithAttributes(base, pt, NULL, desc);
            CFRelease(desc);
        }
        UniChar mCh = 'M';
        CGGlyph mGlyph = 0;
        CTFontGetGlyphsForCharacters(base, &mCh, &mGlyph, 1);
        CGFloat cellW = CTFontGetAdvancesForGlyphs(base, kCTFontOrientationHorizontal, &mGlyph, NULL, 1);
        CGFloat asc = CTFontGetAscent(base);
        CGFloat descH = CTFontGetDescent(base);
        CGFloat lead = CTFontGetLeading(base);
        CGFloat cellH = (asc + descH + lead) * 1.1;
        CGFloat baselineOffset = (cellH + asc - descH) * 0.5;
        fprintf(stderr, "sym-metrics pt=%.1f scale=%.1f cellW=%.3f cellH=%.3f asc=%.3f desc=%.3f lead=%.3f\n",
                pt, scale, cellW, cellH, asc, descH, lead);

        CGFloat imgW = 720.0;
        CGFloat imgH = 260.0;
        NSInteger pxW = (NSInteger)ceil(imgW * scale);
        NSInteger pxH = (NSInteger)ceil(imgH * scale);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, pxW, pxH, 8, pxW * 4, cs,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        CGContextScaleCTM(ctx, scale, scale);
        CGContextSetRGBFillColor(ctx, 0.06, 0.07, 0.09, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 0, imgW, imgH));

        // Helper block to draw cells top-down with optional cell bg.
        void (^drawCell)(CGFloat, CGFloat, uint32_t, CGFloat, CGFloat, CGFloat, bool, CGFloat, CGFloat, CGFloat) =
            ^(CGFloat x, CGFloat topY, uint32_t cp, CGFloat r, CGFloat g, CGFloat b,
              bool hasBg, CGFloat br, CGFloat bg, CGFloat bb) {
                if (hasBg) {
                    CGContextSetRGBFillColor(ctx, br, bg, bb, 1.0);
                    CGContextFillRect(ctx, CGRectMake(x, imgH - topY - cellH, cellW, cellH));
                }
                UniChar u16[2];
                CFIndex n = 1;
                if (cp <= 0xFFFFu) {
                    u16[0] = (UniChar)cp;
                } else {
                    uint32_t v = cp - 0x10000u;
                    u16[0] = (UniChar)(0xD800u | (v >> 10));
                    u16[1] = (UniChar)(0xDC00u | (v & 0x3FFu));
                    n = 2;
                }
                CFStringRef s = CFStringCreateWithCharacters(NULL, u16, n);
                CTFontRef rf = s ? CTFontCreateForString(font, s, CFRangeMake(0, n)) : NULL;
                if (s) CFRelease(s);
                CGGlyph gid[2] = { 0, 0 };
                if (rf && CTFontGetGlyphsForCharacters(rf, u16, gid, n)) {
                    NSColor *col = [NSColor colorWithRed:r green:g blue:b alpha:1.0];
                    CGContextSetFillColorWithColor(ctx, col.CGColor);
                    CGPoint pos = CGPointMake(x, imgH - topY - baselineOffset);
                    CTFontDrawGlyphs(rf, &gid[0], &pos, 1, ctx);
                }
                if (rf) CFRelease(rf);
            };
        void (^drawText)(CGFloat, CGFloat, NSString *, CGFloat, CGFloat, CGFloat) =
            ^(CGFloat x, CGFloat topY, NSString *str, CGFloat r, CGFloat g, CGFloat b) {
                for (NSUInteger i = 0; i < str.length; ) {
                    uint32_t cp = [str characterAtIndex:i];
                    if (CFStringIsSurrogateHighCharacter((UniChar)cp) && i + 1 < str.length) {
                        cp = CFStringGetLongCharacterForSurrogatePair((UniChar)cp, [str characterAtIndex:i + 1]);
                        i += 2;
                    } else {
                        i += 1;
                    }
                    drawCell(x, topY, cp, r, g, b, false, 0, 0, 0);
                    x += cellW;
                }
            };

        // Row 1: Powerlevel10k-style segmented prompt with Powerline separators.
        CGFloat x = 24.0;
        CGFloat y = 24.0;
        // Left cap (round)
        drawCell(x, y, 0xE0B6, 0.22, 0.25, 0.32, false, 0, 0, 0); x += cellW;
        // OS segment
        uint32_t seg1[] = { 0xF179, ' ' };
        for (size_t i = 0; i < 2; i++) { drawCell(x, y, seg1[i], 0.95, 0.96, 0.98, true, 0.22, 0.25, 0.32); x += cellW; }
        // Separator -> blue dir segment
        drawCell(x, y, 0xE0B0, 0.22, 0.25, 0.32, true, 0.16, 0.42, 0.78); x += cellW;
        NSString *dir = @" \uF07B ~/src/pulse ";
        for (NSUInteger i = 0; i < dir.length; i++) { drawCell(x, y, [dir characterAtIndex:i], 1, 1, 1, true, 0.16, 0.42, 0.78); x += cellW; }
        // Separator -> green git segment
        drawCell(x, y, 0xE0B0, 0.16, 0.42, 0.78, true, 0.18, 0.56, 0.34); x += cellW;
        NSString *git = @" \uE0A0 main \uF126 ";
        for (NSUInteger i = 0; i < git.length; i++) { drawCell(x, y, [git characterAtIndex:i], 1, 1, 1, true, 0.18, 0.56, 0.34); x += cellW; }
        // Slant separator -> dark bg
        drawCell(x, y, 0xE0B8, 0.18, 0.56, 0.34, false, 0, 0, 0); x += cellW;
        drawText(x + cellW, y, @"14:02 \uF017", 0.75, 0.80, 0.88);

        // Row 2: One sample from every included set with thin cell-boundary guides.
        y += cellH + 34.0;
        drawText(24.0, y, @"Included sets (cell grid):", 0.65, 0.70, 0.78);
        y += cellH + 8.0;
        uint32_t samples[] = {
            0xE000, 0xE0A0, 0xE0B0, 0xE0B4, 0xE0B8, 0xE0C0, 0xE200,
            0xE300, 0xE5FA, 0xE700, 0xEA60, 0xED00, 0xEE00, 0xF400, 0xF0001
        };
        x = 24.0;
        for (size_t i = 0; i < sizeof(samples) / sizeof(samples[0]); i++) {
            CGContextSetRGBStrokeColor(ctx, 0.25, 0.30, 0.38, 1.0);
            CGContextSetLineWidth(ctx, 0.5);
            CGContextStrokeRect(ctx, CGRectMake(x, imgH - y - cellH, cellW, cellH));
            drawCell(x, y, samples[i], 0.92, 0.95, 0.99, false, 0, 0, 0);
            x += cellW * 2.0;
        }

        // Row 3: Powerline Extra seamless bar test.
        y += cellH + 26.0;
        x = 24.0;
        uint32_t bar[] = { 0xE0B6, 0xE0B0, 0xE0B2, 0xE0B4, 0xE0B8, 0xE0BC, 0xE0C0, 0xE0D6 };
        for (size_t i = 0; i < sizeof(bar) / sizeof(bar[0]); i++) {
            drawCell(x, y, bar[i], 0.92, 0.42, 0.28, true, 0.14, 0.18, 0.26);
            x += cellW;
        }
        drawText(x + cellW * 2, y, @"ABC şğİı \u2500\u2502\u2514 \u28FF \u4E2D \U0001F600", 0.88, 0.90, 0.94);

        CGImageRef img = CGBitmapContextCreateImage(ctx);
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        [png writeToFile:outPath atomically:YES];
        CGImageRelease(img);
        CGContextRelease(ctx);
        if (font != base) CFRelease(font);
        CFRelease(base);
    } else if ([command isEqualToString:@"drop-config"] && fields.count >= 3) {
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
