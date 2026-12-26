// SPDX-License-Identifier: Apache-2.0
// Run as root under ARM32 QEMU in an isolated network namespace, not on a live car.
#undef NDEBUG
#include <assert.h>
#include <dlfcn.h>
#include <hardware/audio.h>
#include <stddef.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(int argc, char **argv) {
    assert(argc == 2);
    // Run as audioserver alongside bridge.py --tone to exercise the real socket.
    int bridge = getuid() == 1041;
    assert(bridge || getuid() == 0);
    void *lib = dlopen(argv[1], RTLD_NOW);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    hw_module_t *module = dlsym(lib, HAL_MODULE_INFO_SYM_AS_STR);
    audio_hw_device_t *dev;
    assert(module && !audio_hw_device_open(module, &dev));
    struct audio_config cfg = {.sample_rate = 48000};
    struct audio_stream_in *in;
    assert(dev->open_input_stream(dev, 1, AUDIO_DEVICE_IN_BUILTIN_MIC, &cfg, &in,
                                  0, "", AUDIO_SOURCE_MIC) == -EINVAL);
    assert(cfg.sample_rate == 24000 && cfg.channel_mask == AUDIO_CHANNEL_IN_MONO);
    assert(!dev->open_input_stream(dev, 1, AUDIO_DEVICE_IN_BUILTIN_MIC, &cfg, &in,
                                   0, "", AUDIO_SOURCE_MIC));
    int16_t pcm[480], silence[480] = {0}, tone[480];
    memset(tone, 42, sizeof(tone));
    assert(in->common.get_buffer_size(&in->common) == sizeof(pcm));
    if (bridge) {
        int good = 0;
        for (int i = 0; i < 150 && good < 40; ++i) {
            assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm));
            int crossings = 0;
            for (int j = 1; j < 480; ++j) crossings += pcm[j-1] < 0 && pcm[j] >= 0;
            if (crossings == 8 || crossings == 9) ++good; // 440 Hz x 20 ms
        }
        assert(good == 40);
        assert(!dev->set_mic_mute(dev, true));
        assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, silence, sizeof(pcm)));
        dev->close_input_stream(dev, in);
        audio_hw_device_close(dev);
        puts("CAR_MIC_BRIDGE_OK");
        return 0;
    }
    assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, silence, sizeof(pcm)));
    assert(!in->common.standby(&in->common));
    int sock = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0);
    struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = "\0sheldon.carplay.mic"};
    assert(!bind(sock, (void *)&addr, offsetof(struct sockaddr_un, sun_path) + sizeof("sheldon.carplay.mic")));
    assert(!listen(sock, 1));
    assert(accept(sock, NULL, NULL) < 0 && errno == EAGAIN);
    for (int i = 0; i < 2; ++i) {
        assert(!dev->set_mic_mute(dev, false));
        assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, silence, sizeof(pcm)));
        int peer = accept(sock, NULL, NULL);
        assert(peer >= 0);
        // Split a sample across reads, then vary delivery by two 20 ms periods.
        uint8_t frames[3][sizeof(pcm)];
        for (size_t j = 0; j < sizeof(frames); j++) ((uint8_t*)frames)[j] = j % 251;
        assert(write(peer, frames, 961) == 961);
        assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, silence, sizeof(pcm)));
        assert(write(peer, (uint8_t*)frames + 961, sizeof(frames) - 961) == sizeof(frames) - 961);
        for (int j = 0; j < 3; j++) {
            assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm));
            assert(!memcmp(pcm, frames[j], sizeof(pcm)));
        }
        assert(in->get_input_frames_lost(in) == 0);
        assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, silence, sizeof(pcm)));
        assert(in->get_input_frames_lost(in) == 480 && in->get_input_frames_lost(in) == 0);
        // After a stall discard three stale blocks, not the current speech.
        assert(write(peer, frames, sizeof(frames)) == sizeof(frames));
        for (int j = 0; j < 3; j++) assert(write(peer, tone, sizeof(tone)) == sizeof(tone));
        assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, tone, sizeof(pcm)));
        assert(in->get_input_frames_lost(in) == 3 * 480);
        if (!i) {
            assert(!dev->set_mic_mute(dev, true));
            assert(in->read(in, pcm, sizeof(pcm)) == sizeof(pcm) && !memcmp(pcm, silence, sizeof(pcm)));
        }
        assert(!in->common.standby(&in->common));
        assert(read(peer, pcm, sizeof(pcm)) == 0);
        close(peer);
    }
    dev->close_input_stream(dev, in);
    audio_hw_device_close(dev);
    close(sock);
    puts("CAR_MIC_HAL_OK");
}
