/* Keys for bench/measure.py through org_kde_kwin_fake_input.
 * Reads "CODE DOWN" lines and answers each with the CLOCK_MONOTONIC time, in
 * nanoseconds, taken just before the event is sent. */
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <wayland-client.h>
#include "fake-input.h"

static struct org_kde_kwin_fake_input *fake;

static void global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version) {
    if (!strcmp(iface, "org_kde_kwin_fake_input"))
        fake = wl_registry_bind(r, name, &org_kde_kwin_fake_input_interface, version < 4 ? version : 4);
}
static void global_remove(void *data, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener listener = {global, global_remove};

int main(void) {
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) return 2;
    wl_registry_add_listener(wl_display_get_registry(display), &listener, NULL);
    wl_display_roundtrip(display);
    if (!fake) return 3;
    org_kde_kwin_fake_input_authenticate(fake, "pulse-bench", "measuring");
    /* The pointer goes to the far corner, away from the windows. */
    org_kde_kwin_fake_input_pointer_motion_absolute(fake, wl_fixed_from_int(5000), wl_fixed_from_int(5000));
    wl_display_roundtrip(display);
    int code, down;
    while (scanf("%d %d", &code, &down) == 2) {
        struct timespec t;
        clock_gettime(CLOCK_MONOTONIC, &t);
        org_kde_kwin_fake_input_keyboard_key(fake, code, down);
        wl_display_flush(display);
        printf("%lld\n", (long long)t.tv_sec * 1000000000LL + t.tv_nsec);
        fflush(stdout);
        wl_display_roundtrip(display);
    }
    return 0;
}
