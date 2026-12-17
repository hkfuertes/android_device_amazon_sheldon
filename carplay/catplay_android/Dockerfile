# Android 13 / armeabi-v7a. Keep the NDK outside the source tree.
FROM debian:bookworm
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential git wget ca-certificates unzip pkg-config perl \
    && rm -rf /var/lib/apt/lists/*
RUN wget -qO /tmp/ndk.zip https://dl.google.com/android/repository/android-ndk-r28c-linux.zip && \
    echo 'a7b54a5de87fecd125a17d54f73c446199e72a64  /tmp/ndk.zip' | sha1sum -c - && \
    unzip -q /tmp/ndk.zip -d /opt && mv /opt/android-ndk-r28c /opt/ndk && rm /tmp/ndk.zip
ENV ANDROID_NDK_HOME=/opt/ndk PATH=/root/.cargo/bin:/opt/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH
RUN wget -qO /tmp/rustup.sh https://sh.rustup.rs && \
    sh /tmp/rustup.sh -y --profile minimal --default-toolchain 1.99.1 --target armv7-linux-androideabi
ENV CARGO_HOME=/cargo \
    CC_armv7_linux_androideabi=armv7a-linux-androideabi33-clang \
    CXX_armv7_linux_androideabi=armv7a-linux-androideabi33-clang++ \
    AR_armv7_linux_androideabi=llvm-ar \
    CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER=armv7a-linux-androideabi33-clang
