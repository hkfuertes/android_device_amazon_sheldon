// SPDX-License-Identifier: GPL-2.0
// Run on a Sheldon test device as both an arm64 and an armeabi-v7a binary.
#include <assert.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <unistd.h>

struct package {
    uint32_t function, size;
    void *in;
    uint32_t in_size;
    void *out;
    uint32_t out_size;
};

static int call(int fd, int op, void *in, int insize, void *out, int outsize) {
    unsigned cmd = _IOWR('g', op, struct package);
    struct package p = {cmd, sizeof(p), in, insize, out, outsize};
    return ioctl(fd, cmd, &p);
}

int main(void) {
    int fd = open("/proc/ged", O_RDONLY | O_CLOEXEC);
    assert(fd >= 0);
    uint32_t regions[] = {2, 8, 24}, result[2] = {0, 1};
    assert(call(fd, 100, regions, sizeof(regions), result, 8) == 0 && !result[1]);
    int copy = dup(result[0]);
    assert(copy >= 0);
    uint32_t set[] = {result[0], 1, 5, 1, 1234}, readback[2] = {1, 1};
    assert(call(fd, 101, set, 16, readback, 8) == 0 && !readback[0] && !readback[1]);
    assert(call(fd, 102, set, 20, readback, 4) == 0 && !readback[0]);
    close(result[0]);
    set[0] = copy;
    assert(call(fd, 101, set, 16, readback, 8) == 0 && readback[1] == 1234);
    uint64_t info[2] = {0, 1};
    assert(call(fd, 105, set, 4, info, 16) == 0 && info[0] && !info[1]);
    set[2] = UINT32_MAX;
    assert(call(fd, 101, set, 16, readback, 8) == -1);
    close(copy);
    close(fd);
    printf("GED_METADATA_OK %zu-bit\n", sizeof(void *) * 8);
}
