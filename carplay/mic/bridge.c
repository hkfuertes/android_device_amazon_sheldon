// SPDX-License-Identifier: Apache-2.0
// One AudioFlinger recording per adb shell -T. No TCP listener or audio files.
#define _GNU_SOURCE
#include <poll.h>
#include <stddef.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(void) {
    if (getuid() != 0) return 1;
    int server = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = "\0sheldon.carplay.mic"};
    if (server < 0 || bind(server, (void *)&addr, offsetof(struct sockaddr_un, sun_path)
            + sizeof("sheldon.carplay.mic")) || listen(server, 1)) {
        perror("Sheldon mic socket");
        return 1;
    }
    struct pollfd fds[] = {{STDIN_FILENO, POLLIN, 0}, {server, POLLIN, 0}};
    int client;
    for (;;) {
        if (poll(fds, 2, -1) < 0) return 1;
        if (fds[0].revents) return 0; // ADB disconnected while idle.
        client = accept(server, NULL, NULL);
        if (client < 0) return 1;
        struct ucred peer;
        socklen_t len = sizeof(peer);
        if (!getsockopt(client, SOL_SOCKET, SO_PEERCRED, &peer, &len) &&
                len == sizeof(peer) && peer.uid == 1041) break; // AID_AUDIOSERVER
        close(client);
    }
    close(server);
    puts("RECORD");
    fflush(stdout);
    fds[1].fd = client;
    char pcm[960]; // 20 ms, 24 kHz mono PCM16 LE, matching input.cpp.
    size_t used = 0;
    for (;;) {
        if (poll(fds, 2, -1) < 0) return 1;
        if (fds[1].revents) return 0; // Mute or standby, including before FFmpeg starts.
        ssize_t n = read(STDIN_FILENO, pcm + used, sizeof(pcm) - used);
        if (n <= 0) return n < 0;
        used += n;
        if (used == sizeof(pcm)) {
            if (send(client, pcm, used, MSG_NOSIGNAL | MSG_DONTWAIT) != (ssize_t)used) return 0;
            used = 0;
        }
    }
}
