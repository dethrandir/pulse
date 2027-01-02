#include <errno.h>
#include <stdint.h>

uint64_t blood_linux_frame(uint64_t host, uint64_t op, uint64_t arg) {
    return 0;
}

uint64_t blood_linux_gpu(uint64_t host, uint64_t op) {
    // The macOS host initializes its renderer synchronously.
    return 1;
}

uint64_t blood_linux_refresh(uint64_t host) {
    return 0;
}

uint64_t blood_linux_pending(uint64_t host) {
    return 0;
}

uint64_t blood_linux_activate(uint64_t host, const uint8_t *token, uint64_t length) {
    return 0;
}

int inotify_init1(int flags) {
    errno = ENOSYS;
    return -1;
}

int inotify_add_watch(int fd, const char *path, uint32_t mask) {
    errno = ENOSYS;
    return -1;
}
