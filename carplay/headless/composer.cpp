// SPDX-License-Identifier: Apache-2.0
// Car only: give SurfaceFlinger its required primary before the USB peer exists.
// HWC2OnFbAdapter provides the hotplug event, client composition and software VSYNC.
#define LOG_TAG "SheldonDisplay"
#include <binder/ProcessState.h>
#include <composer-passthrough/2.1/HwcLoader.h>
#include <hidl/LegacySupport.h>
#include <sched.h>

using namespace android::hardware::graphics::composer::V2_1::passthrough;

// Bootstrap mode only. WindowManager applies the car's dimensions after negotiation.
// No framebuffer, HDMI scanout, mapped pixels or retained buffer handles.
static framebuffer_device_t primary = {
    .common = {.close = [](hw_device_t*) { return 0; }},
    .width = 1280,
    .height = 720,
    .stride = 1280,
    .format = HAL_PIXEL_FORMAT_RGBA_8888,
    .xdpi = 240,
    .ydpi = 240,
    .fps = 60,
    .post = [](framebuffer_device_t*, buffer_handle_t) { return 0; },
};

int main() {
    android::ProcessState::initWithDriver("/dev/vndbinder");
    android::ProcessState::self()->setThreadPoolMaxThreadCount(4);
    android::ProcessState::self()->startThreadPool();
    sched_param param = {.sched_priority = 2};
    if (sched_setscheduler(0, SCHED_FIFO | SCHED_RESET_ON_FORK, &param))
        ALOGW("Cannot enable real-time scheduling");
    android::hardware::configureRpcThreadpool(4, true);

    auto hal = std::make_unique<HwcHal>();
    // Same fence contract as the stock gralloc framebuffer fallback.
    if (!hal->initWithDevice(new android::HWC2OnFbAdapter(&primary), false)) return 1;
    android::sp<android::hardware::graphics::composer::V2_1::IComposer> composer =
            HwcLoader::createComposer(std::move(hal));
    if (!composer || composer->registerAsService() != android::NO_ERROR) return 1;
    ALOGI("Headless primary %ux%u @ %.0f Hz", primary.width, primary.height, primary.fps);
    android::hardware::joinRpcThreadpool();
    return 1;
}
