// SPDX-License-Identifier: Apache-2.0
// Native CarPlay video probe: SurfaceFlinger -> PowerVR YV12 -> MTK AVC.
// stdout uses the same packet framing as scrcpy. Write 'K' on stdin for an IDR.
#include "gpu.h"
#include <android-base/file.h>
#include <android-base/parseint.h>
#include <android/hardware_buffer.h>
#include <binder/ProcessState.h>
#include <gui/BufferQueue.h>
#include <gui/GLConsumer.h>
#include <gui/SurfaceComposerClient.h>
#include <media/NdkMediaCodec.h>
#include <ui/DisplayState.h>
#include <ui/GraphicBuffer.h>
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#include <atomic>
#include <chrono>
#include <endian.h>
#include <poll.h>
#include <sys/eventfd.h>
#include <thread>

using namespace android;
using namespace std::chrono;
using Client = SurfaceComposerClient;

struct Frames : ConsumerBase::FrameAvailableListener {
    const int fd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    ~Frames() override { close(fd); }
    void onFrameAvailable(const BufferItem&) override { eventfd_write(fd, 1); }
};

static bool drain(AMediaCodec* codec) {
    AMediaCodecBufferInfo info{};
    ssize_t index = AMediaCodec_dequeueOutputBuffer(codec, &info, 100000);
    if (index < 0) return index == AMEDIACODEC_INFO_TRY_AGAIN_LATER ||
            index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED || index == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED;
    size_t size;
    auto* data = AMediaCodec_getOutputBuffer(codec, index, &size);
    bool ok = !(info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
    if (ok && info.size > 0) {
        uint64_t pts = info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG ? 1ULL << 62 :
                uint64_t(info.presentationTimeUs) | (info.flags & 1 ? 1ULL << 61 : 0);
        uint64_t flags = htobe64(pts);
        uint32_t length = htobe32(info.size);
        ok = data && size >= size_t(info.size) && base::WriteFully(1, &flags, sizeof(flags)) &&
             base::WriteFully(1, &length, sizeof(length)) && base::WriteFully(1, data, info.size);
    }
    return AMediaCodec_releaseOutputBuffer(codec, index, false) == AMEDIA_OK && ok;
}

static bool draw(ANativeWindow* window, GLConsumer& input, int w, int h) {
    ANativeWindowBuffer* buf;
    if (native_window_dequeue_buffer_and_wait(window, &buf)) return false;
    float matrix[16];
    input.getTransformMatrix(matrix);
    if (buf->width != w || buf->height != h || buf->format != HAL_PIXEL_FORMAT_YV12 ||
        !gpuRender(GraphicBuffer::from(buf)->toAHardwareBuffer(), matrix) ||
        native_window_set_buffers_timestamp(window, systemTime(SYSTEM_TIME_MONOTONIC))) {
        window->cancelBuffer(window, buf, -1);
        return false;
    }
    return window->queueBuffer(window, buf, -1) == 0;
}

static bool project(const sp<IBinder>& primary, const sp<IBinder>& display,
                    const sp<IGraphicBufferProducer>& producer, int w, int h) {
    ui::DisplayState state;
    if (Client::getDisplayState(primary, &state) != OK) return false;
    Rect src(state.layerStackSpaceRect);
    if (src.isEmpty()) return false;
    const float scale = std::min(float(w) / src.getWidth(), float(h) / src.getHeight());
    int x = (w - int(src.getWidth() * scale)) / 2;
    int y = (h - int(src.getHeight() * scale)) / 2;
    Client::Transaction t;
    t.setDisplaySurface(display, producer);
    t.setDisplayLayerStack(display, state.layerStack);
    t.setDisplayProjection(display, ui::ROTATION_0, src, Rect(x, y, w-x, h-y));
    return t.apply() == OK;
}

int main(int argc, char** argv) {
    int w, h, fps, bitrate;
    if (argc != 5 || !base::ParseInt(argv[1], &w, 128, 1920) || w % 32 ||
        !base::ParseInt(argv[2], &h, 128, 1920) || h % 2 || std::min(w, h) > 1080 ||
        !base::ParseInt(argv[3], &fps, 1, 60) || !base::ParseInt(argv[4], &bitrate, 1, 100000000)) {
        fprintf(stderr, "usage: carplay-video WIDTH HEIGHT FPS BITRATE\n");
        return 2;
    }
    ProcessState::self()->startThreadPool();
    auto primary = Client::getInternalDisplayToken();
    if (!primary) return 3;
    auto* codec = AMediaCodec_createCodecByName("OMX.MTK.VIDEO.ENCODER.AVC");
    if (!codec) return 4;
    auto* format = AMediaFormat_new();
    AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, "video/avc");
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_WIDTH, w);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_HEIGHT, h);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_FORMAT, 0x7f000789); // AndroidOpaque
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_BIT_RATE, bitrate);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_FRAME_RATE, fps);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_I_FRAME_INTERVAL, 1);
    auto err = AMediaCodec_configure(codec, format, nullptr, nullptr, AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
    AMediaFormat_delete(format);
    ANativeWindow* window = nullptr;
    if (err || AMediaCodec_createInputSurface(codec, &window) ||
        native_window_api_connect(window, NATIVE_WINDOW_API_CAMERA) ||
        native_window_set_buffers_format(window, HAL_PIXEL_FORMAT_YV12) ||
        native_window_set_usage(window, AHARDWAREBUFFER_USAGE_GPU_COLOR_OUTPUT |
            AHARDWAREBUFFER_USAGE_VIDEO_ENCODE | AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE) ||
        AMediaCodec_start(codec)) return 5;

    int tex = gpuInit(w, h);
    if (!tex) return 6;
    sp<IGraphicBufferProducer> producer;
    sp<IGraphicBufferConsumer> consumer;
    BufferQueue::createBufferQueue(&producer, &consumer);
    auto input = sp<GLConsumer>::make(consumer, tex, GL_TEXTURE_EXTERNAL_OES, true, false);
    auto frames = sp<Frames>::make();
    if (frames->fd < 0 || input->setDefaultBufferSize(w, h) != OK) return 7;
    input->setFrameAvailableListener(frames);
    auto display = Client::createDisplay(String8("CarPlay"), false);
    if (!display || !project(primary, display, producer, w, h)) return 8;

    std::atomic<bool> running = true;
    std::thread output([&] {
        while (running && drain(codec)) {}
        running = false;
        eventfd_write(frames->fd, 1);
    });
    auto next = steady_clock::now();
    bool haveFrame = false;
    pollfd events[] = {{frames->fd, POLLIN, 0}, {0, POLLIN, 0}};
    while (running && TEMP_FAILURE_RETRY(poll(events, 2, -1)) > 0) {
        bool redraw = false;
        if (events[1].revents) {
            char key;
            if (read(0, &key, 1) != 1) break;
            if (key == 'P' && !project(primary, display, producer, w, h)) break;
            if (key == 'K' || key == 'P') {
                auto* sync = AMediaFormat_new();
                AMediaFormat_setInt32(sync, "request-sync", 0);
                AMediaCodec_setParameters(codec, sync);
                AMediaFormat_delete(sync);
                redraw = haveFrame;
            }
        }
        if (events[0].revents) {
            if (fps < 60) std::this_thread::sleep_until(next);
            eventfd_t count;
            if (eventfd_read(frames->fd, &count) || input->updateTexImage() != OK) break;
            redraw = haveFrame = true;
        }
        if (redraw && !draw(window, *input, w, h)) break;
        if (redraw) next = steady_clock::now() + nanoseconds(1000000000 / fps);
    }
    running = false;
    output.join();
    Client::destroyDisplay(display);
    input->abandon();
    input.clear();
    gpuRelease();
    native_window_api_disconnect(window, NATIVE_WINDOW_API_CAMERA);
    ANativeWindow_release(window);
    AMediaCodec_stop(codec);
    AMediaCodec_delete(codec);
    return 0;
}
