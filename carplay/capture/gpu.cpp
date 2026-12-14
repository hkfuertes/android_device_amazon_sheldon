// One GL context per capture process; Android releases its resources on process exit.
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl31.h>
#include <GLES2/gl2ext.h>
#include <android/hardware_buffer_jni.h>
#include <cstdio>
#include <cstdlib>

#define CHECK(expr) do { if (!(expr)) { \
    fprintf(stderr, "%s failed (GL %x, EGL %x)\n", #expr, glGetError(), eglGetError()); \
    exit(2); \
} } while (0)

static EGLDisplay display;

extern "C" JNIEXPORT void JNICALL Java_com_genymobile_scrcpy_video_Gpu_release(JNIEnv*, jclass) {
    EGLContext ctx = eglGetCurrentContext();
    EGLSurface surface = eglGetCurrentSurface(EGL_DRAW);
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroySurface(display, surface);
    eglDestroyContext(display, ctx);
    eglTerminate(display);
}
static GLuint output;
static GLint transform;
static PFNEGLGETNATIVECLIENTBUFFERANDROIDPROC nativeBuffer;
static PFNEGLCREATEIMAGEKHRPROC createImage;
static PFNEGLDESTROYIMAGEKHRPROC destroyImage;
static PFNGLEGLIMAGETARGETTEXTURE2DOESPROC bindImage;

static GLuint compile(GLenum type, const char* src) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &src, nullptr);
    glCompileShader(shader);
    GLint ok;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[1024];
        glGetShaderInfoLog(shader, sizeof(log), nullptr, log);
        fprintf(stderr, "%s\n", log);
        exit(2);
    }
    return shader;
}

extern "C" JNIEXPORT jint JNICALL Java_com_genymobile_scrcpy_video_Gpu_init(JNIEnv*, jclass, jint width, jint height) {
    display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    CHECK(eglInitialize(display, nullptr, nullptr));
    EGLConfig cfg;
    EGLint n;
    EGLint attrs[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT_KHR,
                      EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_NONE};
    CHECK(eglChooseConfig(display, attrs, &cfg, 1, &n) && n == 1);
    EGLint ctx[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    EGLint pb[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    auto context = eglCreateContext(display, cfg, EGL_NO_CONTEXT, ctx);
    auto surface = eglCreatePbufferSurface(display, cfg, pb);
    CHECK(eglMakeCurrent(display, surface, surface, context));
    fprintf(stderr, "%s %s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));

    nativeBuffer = (decltype(nativeBuffer))eglGetProcAddress("eglGetNativeClientBufferANDROID");
    createImage = (decltype(createImage))eglGetProcAddress("eglCreateImageKHR");
    destroyImage = (decltype(destroyImage))eglGetProcAddress("eglDestroyImageKHR");
    bindImage = (decltype(bindImage))eglGetProcAddress("glEGLImageTargetTexture2DOES");
    CHECK(nativeBuffer && createImage && destroyImage && bindImage);
    GLuint program = glCreateProgram();
    glAttachShader(program, compile(GL_VERTEX_SHADER, R"(#version 300 es
uniform mat4 transform;
out vec2 uv;
void main() {
    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    gl_Position = vec4(p * 2. - 1., 0., 1.);
    uv = (transform * vec4(p.x, 1. - p.y, 0., 1.)).xy;
})"));
    glAttachShader(program, compile(GL_FRAGMENT_SHADER, R"(#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
#extension GL_EXT_YUV_target : require
precision highp float;
uniform highp samplerExternalOES rgb;
in vec2 uv;
layout(yuv) out vec4 result;
void main() {
    result = vec4(rgb_2_yuv(texture(rgb, uv).rgb, itu_601), 1.);
})"));
    glLinkProgram(program);
    GLint linked;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    CHECK(linked);
    glUseProgram(program);
    transform = glGetUniformLocation(program, "transform");
    GLuint input, fbo;
    glGenTextures(1, &input);
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, input);
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glGenTextures(1, &output);
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glViewport(0, 0, width, height);
    glDisable(GL_DITHER);
    CHECK(glGetError() == GL_NO_ERROR);
    return input;
}

extern "C" JNIEXPORT void JNICALL Java_com_genymobile_scrcpy_video_Gpu_render(JNIEnv* env, jclass, jobject dst, jfloatArray matrix) {
    auto buffer = AHardwareBuffer_fromHardwareBuffer(env, dst);
    CHECK(buffer);
    auto image = createImage(display, EGL_NO_CONTEXT, EGL_NATIVE_BUFFER_ANDROID, nativeBuffer(buffer), nullptr);
    CHECK(image != EGL_NO_IMAGE_KHR);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, output);
    bindImage(GL_TEXTURE_EXTERNAL_OES, image);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_EXTERNAL_OES, output, 0);
    destroyImage(display, image);
    glActiveTexture(GL_TEXTURE0);
    CHECK(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
    float mat[16];
    env->GetFloatArrayRegion(matrix, 0, 16, mat);
    glUniformMatrix4fv(transform, 1, GL_FALSE, mat);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    CHECK(glGetError() == GL_NO_ERROR);
    // ImageWriter won't wait for this GL context. Finish before handing the image to the codec.
    glFinish();
}
