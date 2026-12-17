#pragma once

struct AHardwareBuffer;

// Must run on one EGL thread. The texture returned by gpuInit is GL_TEXTURE_EXTERNAL_OES.
int gpuInit(int width, int height);
bool gpuRender(AHardwareBuffer* buffer, const float* matrix);
void gpuRelease();
