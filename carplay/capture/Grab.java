// LG-sized capture for Sheldon. With no arguments: standalone 30 s Annex-B probe.
import android.graphics.ImageFormat;
import android.graphics.Rect;
import android.graphics.SurfaceTexture;
import android.hardware.HardwareBuffer;
import android.media.Image;
import android.media.ImageWriter;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.view.Surface;
import android.view.SurfaceControl;

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;

public final class Grab {
    private static final int W = 800, H = 480;
    private static native int init(int width, int height);
    private static native void render(HardwareBuffer dst, float[] transform);
    private static int frames, keys;

    private static void drain(MediaCodec codec, boolean framed) {
        ByteBuffer header = ByteBuffer.allocate(12);
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        FileChannel out = new FileOutputStream(FileDescriptor.out).getChannel();
        try {
            while (true) {
                int index = codec.dequeueOutputBuffer(info, 1_000_000);
                if (index < 0) continue;
                if (info.size > 0) {
                    ByteBuffer data = codec.getOutputBuffer(index);
                    if (framed) {
                        // Same big-endian frame header as scrcpy. Keep stdout binary only.
                        long pts = info.presentationTimeUs;
                        if ((info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) pts = 1L << 62;
                        else if ((info.flags & MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0) pts |= 1L << 61;
                        header.clear();
                        header.putLong(pts).putInt(data.remaining()).flip();
                        while (header.hasRemaining()) out.write(header);
                    }
                    while (data.hasRemaining()) out.write(data);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) frames++;
                    if ((info.flags & MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0) keys++;
                }
                codec.releaseOutputBuffer(index, false);
                if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return;
            }
        } catch (Exception e) {
            e.printStackTrace();
            System.exit(2);
        }
    }

    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        boolean framed = args.length != 0;
        System.load(framed ? args[0] : "/data/local/tmp/sheldonbench/libgpu.so");
        SurfaceTexture input = new SurfaceTexture(init(W, H));
        input.setDefaultBufferSize(W, H);
        Surface surface = new Surface(input);
        HandlerThread callbacks = new HandlerThread("frames");
        callbacks.start();
        Semaphore ready = new Semaphore(0);
        input.setOnFrameAvailableListener(t -> ready.release(), new Handler(callbacks.getLooper()));

        MediaFormat format = MediaFormat.createVideoFormat("video/avc", W, H);
        format.setInteger(MediaFormat.KEY_FRAME_RATE, 60);
        format.setInteger(MediaFormat.KEY_BIT_RATE, framed ? Integer.parseInt(args[1]) : 8_000_000);
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);
        MediaCodec codec = MediaCodec.createByCodecName("OMX.MTK.VIDEO.ENCODER.AVC");
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        Surface sink = codec.createInputSurface();
        // MTK misreads chroma with flexible YUV_420_888 on this surface. Require YV12.
        ImageWriter writer = new ImageWriter.Builder(sink).setMaxImages(3)
                .setHardwareBufferFormat(ImageFormat.YV12)
                .setUsage(HardwareBuffer.USAGE_GPU_COLOR_OUTPUT | HardwareBuffer.USAGE_VIDEO_ENCODE
                        | HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE).build();
        codec.start();
        Thread drain = new Thread(() -> drain(codec, framed));
        drain.start();

        IBinder display = SurfaceControl.createDisplay("SheldonBench", false);
        Rect rect = new Rect(0, 0, W, H);
        try (SurfaceControl.Transaction t = new SurfaceControl.Transaction()) {
            t.setDisplaySurface(display, surface).setDisplayLayerStack(display, 0)
                    .setDisplayProjection(display, 0, rect, rect).apply();
        }
        long start = System.nanoTime();
        int sent = 0;
        float[] transform = new float[16];
        while (framed || System.nanoTime() - start < 30_000_000_000L) {
            boolean changed = ready.tryAcquire(50, TimeUnit.MILLISECONDS);
            // The car may request an IDR even while the screen is completely static.
            if (framed && System.in.available() > 0) {
                System.in.read();
                Bundle request = new Bundle();
                request.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0);
                codec.setParameters(request);
            } else if (!changed) continue;
            if (changed) {
                ready.drainPermits();
                input.updateTexImage();
                input.getTransformMatrix(transform);
            } else if (sent == 0) continue;
            Image image = writer.dequeueInputImage();
            try (HardwareBuffer buffer = image.getHardwareBuffer()) {
                if (buffer.getFormat() != ImageFormat.YV12 || buffer.getWidth() != W
                        || buffer.getHeight() != H) throw new IOException("unexpected encoder buffer");
                render(buffer, transform);
            }
            image.setTimestamp(System.nanoTime());
            writer.queueInputImage(image);
            sent++;
        }
        long elapsed = System.nanoTime() - start;
        codec.signalEndOfInputStream();
        drain.join(3000);
        System.err.printf("%d/%d frames, %d keyframes, %.2f fps%n", frames, sent, keys, frames * 1e9 / elapsed);
        if (drain.isAlive() || frames != sent || keys == 0) System.exit(1);
        SurfaceControl.destroyDisplay(display);
        writer.close();
        codec.stop();
        codec.release();
        sink.release();
        surface.release();
        input.release();
        callbacks.quit();
        System.exit(0);
    }
}
