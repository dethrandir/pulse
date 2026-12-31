/* Fake keyboard and mouse for a KWin session, through org_kde_kwin_fake_input.
 * Commands run in order; run.sh starts KWin with the permission check off.
 *
 *   m X Y        move the pointer to screen coordinates
 *   d / u        press / release the left button
 *   R / r        press / release the right button
 *   M / n        press / release the middle button
 *   w STEPS      scroll the wheel, negative is up
 *   D CODE       press a key (evdev code)
 *   U CODE       release a key
 *   k CODE       tap a key
 *   t TEXT       type text (needs the US layout that run.sh sets; \n is Enter)
 *   s MS         sleep
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wayland-client.h>
#include "fake-input.h"

static struct org_kde_kwin_fake_input *f;
static struct wl_display *display;

static void global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version) {
    if (!strcmp(iface, "org_kde_kwin_fake_input"))
        f = wl_registry_bind(r, name, &org_kde_kwin_fake_input_interface, version < 4 ? version : 4);
}
static void global_remove(void *data, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener listener = {global, global_remove};

static void flush(int ms) {
    wl_display_roundtrip(display);
    usleep(ms * 1000);
}
static void key(int code, int down) { org_kde_kwin_fake_input_keyboard_key(f, code, down); }
static void button(int code, int down) { org_kde_kwin_fake_input_button(f, code, down); }
static void tap(int code, int shift) {
    if (shift) key(42, 1);
    key(code, 1);
    flush(8);
    key(code, 0);
    if (shift) key(42, 0);
    flush(8);
}

static void type_text(const char *s) {
    /* US layout: each row pairs the plain and shifted characters with consecutive evdev codes. */
    static const struct { int first; const char *plain, *shifted; } rows[] = {
        {2, "1234567890-=", "!@#$%^&*()_+"}, {16, "qwertyuiop[]", "QWERTYUIOP{}"},
        {30, "asdfghjkl;'`", "ASDFGHJKL:\"~"}, {43, "\\zxcvbnm,./", "|ZXCVBNM<>?"},
    };
    for (; *s; s++) {
        if (*s == ' ') { tap(57, 0); continue; }
        if (*s == '\n') { tap(28, 0); continue; }
        if (*s == '\t') { tap(15, 0); continue; }
        int found = 0;
        for (size_t i = 0; i < sizeof rows / sizeof *rows && !found; i++) {
            const char *p = strchr(rows[i].plain, *s), *q = strchr(rows[i].shifted, *s);
            if (p) tap(rows[i].first + (int)(p - rows[i].plain), 0), found = 1;
            else if (q) tap(rows[i].first + (int)(q - rows[i].shifted), 1), found = 1;
        }
        if (!found) fprintf(stderr, "fake: cannot type byte 0x%02x\n", (unsigned char)*s);
    }
}

int main(int argc, char **argv) {
    display = wl_display_connect(NULL);
    if (!display) { fputs("fake: no wayland display\n", stderr); return 2; }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &listener, NULL);
    wl_display_roundtrip(display);
    if (!f) { fputs("fake: compositor offers no fake input\n", stderr); return 3; }
    org_kde_kwin_fake_input_authenticate(f, "pulse-live", "testing");

    for (int i = 1; i < argc; i++) {
        char op = argv[i][0];
        int need = op == 'm' ? 2 : strchr("wDUkts", op) ? 1 : 0;
        if (strlen(argv[i]) != 1 || !strchr("mduRrMnwDUkts", op) || i + need >= argc) {
            fprintf(stderr, "fake: bad command '%s'\n", argv[i]);
            return 1;
        }
        const char *a = need ? argv[i + 1] : "";
        switch (op) {
        case 'm':
            org_kde_kwin_fake_input_pointer_motion_absolute(f, wl_fixed_from_double(atof(a)),
                                                           wl_fixed_from_double(atof(argv[i + 2])));
            break;
        case 'd': button(0x110, 1); break;
        case 'u': button(0x110, 0); break;
        case 'R': button(0x111, 1); break;
        case 'r': button(0x111, 0); break;
        case 'M': button(0x112, 1); break;
        case 'n': button(0x112, 0); break;
        case 'w': org_kde_kwin_fake_input_axis(f, 0, wl_fixed_from_double(15 * atof(a))); break;
        case 'D': key(atoi(a), 1); break;
        case 'U': key(atoi(a), 0); break;
        case 'k': tap(atoi(a), 0); break;
        case 't': type_text(a); break;
        case 's': flush(atoi(a)); break;
        }
        i += need;
        flush(25);
    }
    wl_display_disconnect(display);
    return 0;
}
