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
