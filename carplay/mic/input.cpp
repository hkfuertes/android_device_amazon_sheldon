// SPDX-License-Identifier: Apache-2.0
// Input-only legacy HAL, loaded by fireos.hardware.audio.service (HIDL 4.0).
#include <hardware/audio.h>
#include <android/log.h>
#include <algorithm>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <atomic>
#include <chrono>
#include <thread>

namespace {
using namespace std::chrono;
constexpr uint32_t rate = 24000;
constexpr size_t period = rate / 50 * sizeof(int16_t);
constexpr char endpoint[] = "\0sheldon.carplay.mic";
std::atomic<bool> muted{false};

// The daemon runs as root. Never consume samples from a lookalike socket.
int connectMic() {
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0) return -1;
    sockaddr_un addr{.sun_family = AF_UNIX};
    memcpy(addr.sun_path, endpoint, sizeof(endpoint) - 1);
    ucred peer{};
    socklen_t len = sizeof(peer);
    if (connect(fd, reinterpret_cast<sockaddr*>(&addr),
                offsetof(sockaddr_un, sun_path) + sizeof(endpoint) - 1) == 0 &&
        getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &peer, &len) == 0 &&
        len == sizeof(peer) && peer.uid == 0) return fd;
    close(fd);
    return -1;
}

struct Input : audio_stream_in {
    int fd = -1;
    steady_clock::time_point next{}, retry{};

    // A stream socket has no frame boundaries. Keep two extra 20 ms periods
    // in reserve and never splice silence into a partially received sample.
    uint8_t fifo[6 * period];
    size_t queued = 0;
    bool playing = false;
    uint32_t delivered = 0, gaps = 0, dropped = 0, late = 0;
    std::atomic<uint32_t> lost{0};

    void disconnect() {
        if (fd >= 0) {
            close(fd);
            __android_log_print(ANDROID_LOG_INFO, "SheldonMic",
                    "24k frames=%u gaps=%u dropped=%u late_reads=%u", delivered, gaps, dropped, late);
        }
        fd = -1;
        queued = delivered = gaps = dropped = late = 0;
        playing = false;
    }

    void pull(uint8_t* dst, size_t size) {
        while (queued < sizeof(fifo)) {
            ssize_t n = TEMP_FAILURE_RETRY(recv(fd, fifo + queued, sizeof(fifo) - queued, 0));
            if (n < 0 && errno == EAGAIN) break;
            if (n <= 0) {
                disconnect();
                return;
            }
            queued += n;
        }
        if (!playing && queued < 3 * period) return;
        if (queued < size) {
            playing = false;
            ++gaps;
            lost += size / 2;
            return;
        }
        playing = true;
        // Bound latency after a delayed AudioFlinger read. Drop whole periods only.
        size_t skip = queued == sizeof(fifo) ? 3 * period : 0;
        dropped += skip / 2;
        lost += skip / 2;
        memcpy(dst, fifo + skip, size);
        delivered += size / 2;
        queued -= skip + size;
        memmove(fifo, fifo + skip + size, queued);
    }

    // Don't request duplex on open: AudioPolicy also probes inputs at boot.
    ssize_t capture(void* dst, size_t bytes) {
        if (bytes % sizeof(int16_t)) return -EINVAL;
        auto now = steady_clock::now();
        if (muted) {
            disconnect();
        } else if (fd < 0 && now >= retry) {
            fd = connectMic();
            retry = now + milliseconds(250);
        }
        // Bound each read even when the car is absent or switching audio modes.
        if (next < now - milliseconds(20)) {
            if (playing) ++late;
            next = now;
        }
        memset(dst, 0, bytes);
        for (size_t pos = 0; pos < bytes; pos += period) {
            size_t size = std::min(period, bytes - pos);
            next += nanoseconds(size * 1000000000LL / (rate * sizeof(int16_t)));
            std::this_thread::sleep_until(next);
            if (muted) disconnect();
            if (fd >= 0) pull(static_cast<uint8_t*>(dst) + pos, size);
        }
        return bytes;
    }
};

int openInput(audio_hw_device*, audio_io_handle_t, audio_devices_t devices, audio_config* cfg,
              audio_stream_in** out, audio_input_flags_t, const char*, audio_source_t) {
    *out = nullptr;
    if (devices != AUDIO_DEVICE_IN_BUILTIN_MIC) return -EINVAL;
    bool supported = (!cfg->sample_rate || cfg->sample_rate == rate) &&
            (!cfg->channel_mask || cfg->channel_mask == AUDIO_CHANNEL_IN_MONO) &&
            (!cfg->format || cfg->format == AUDIO_FORMAT_PCM_16_BIT);
    cfg->sample_rate = rate;
    cfg->channel_mask = AUDIO_CHANNEL_IN_MONO;
    cfg->format = AUDIO_FORMAT_PCM_16_BIT;
    if (!supported) return -EINVAL;

    auto* in = new Input{};
    auto& s = in->common;
    s.get_sample_rate = [](const audio_stream*) { return rate; };
    s.set_sample_rate = [](audio_stream*, uint32_t r) { return r == rate ? 0 : -EINVAL; };
    s.get_buffer_size = [](const audio_stream*) { return period; };
    s.get_channels = [](const audio_stream*) { return AUDIO_CHANNEL_IN_MONO; };
    s.get_format = [](const audio_stream*) { return AUDIO_FORMAT_PCM_16_BIT; };
    s.set_format = [](audio_stream*, audio_format_t f) { return f == AUDIO_FORMAT_PCM_16_BIT ? 0 : -EINVAL; };
    s.standby = [](audio_stream* stream) {
        auto* input = static_cast<Input*>(reinterpret_cast<audio_stream_in*>(stream));
        input->disconnect();
        input->retry = {};
        input->next = {};
        return 0;
    };
    s.dump = [](const audio_stream*, int) { return 0; };
    s.get_device = [](const audio_stream*) -> audio_devices_t { return AUDIO_DEVICE_IN_BUILTIN_MIC; };
    s.set_device = [](audio_stream*, audio_devices_t) { return 0; };
    s.set_parameters = [](audio_stream*, const char*) { return 0; };
    s.get_parameters = [](const audio_stream*, const char*) { return strdup(""); };
    s.add_audio_effect = s.remove_audio_effect = [](const audio_stream*, effect_handle_t) { return 0; };
    in->set_gain = [](audio_stream_in*, float) { return -ENOSYS; };
    in->get_input_frames_lost = [](audio_stream_in* stream) {
        return static_cast<Input*>(stream)->lost.exchange(0);
    };
    in->read = [](audio_stream_in* stream, void* dst, size_t bytes) {
        return static_cast<Input*>(stream)->capture(dst, bytes);
    };
    *out = in;
    return 0;
}

int openDevice(const hw_module_t* module, const char* name, hw_device_t** out) {
    if (strcmp(name, AUDIO_HARDWARE_INTERFACE)) return -EINVAL;
    auto* dev = new audio_hw_device{};
    dev->common.tag = HARDWARE_DEVICE_TAG;
    dev->common.version = AUDIO_DEVICE_API_VERSION_2_0;
    dev->common.module = const_cast<hw_module_t*>(module);
    dev->common.close = [](hw_device_t* d) { delete reinterpret_cast<audio_hw_device*>(d); return 0; };
    dev->init_check = [](const audio_hw_device*) { return 0; };
    dev->set_mode = [](audio_hw_device*, audio_mode_t) { return 0; };
    dev->set_mic_mute = [](audio_hw_device*, bool mute) { muted = mute; return 0; };
    dev->get_mic_mute = [](const audio_hw_device*, bool* mute) { *mute = muted; return 0; };
    dev->set_parameters = [](audio_hw_device*, const char*) { return 0; };
    dev->get_parameters = [](const audio_hw_device*, const char*) { return strdup(""); };
    dev->get_input_buffer_size = [](const audio_hw_device*, const audio_config*) { return period; };
    dev->open_input_stream = openInput;
    dev->close_input_stream = [](audio_hw_device*, audio_stream_in* stream) {
        auto* in = static_cast<Input*>(stream);
        in->disconnect();
        delete in;
    };
    dev->dump = [](const audio_hw_device*, int) { return 0; };
    *out = &dev->common;
    return 0;
}

hw_module_methods_t methods{.open = openDevice};
} // namespace

extern "C" {
__attribute__((visibility("default"))) audio_module HAL_MODULE_INFO_SYM = {.common = {
    .tag = HARDWARE_MODULE_TAG,
    .module_api_version = AUDIO_MODULE_API_VERSION_0_1,
    .hal_api_version = HARDWARE_HAL_API_VERSION,
    .id = AUDIO_HARDWARE_MODULE_ID,
    .name = "Sheldon CarPlay microphone",
    .author = "Sheldon",
    .methods = &methods,
}};
}
