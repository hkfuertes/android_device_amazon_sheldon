FROM rust:1.97.1-bookworm
RUN dpkg --add-architecture arm64 && apt-get update && \
    apt-get install -y --no-install-recommends gcc-aarch64-linux-gnu libc6-dev-arm64-cross \
    pkg-config cmake libclang-dev libssl-dev:arm64 libusb-1.0-0-dev:arm64 libdbus-1-dev:arm64 && \
    rm -rf /var/lib/apt/lists/* && rustup target add aarch64-unknown-linux-gnu
ENV CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc \
    CC_aarch64_unknown_linux_gnu=aarch64-linux-gnu-gcc PKG_CONFIG_ALLOW_CROSS=1 \
    PKG_CONFIG_LIBDIR_aarch64_unknown_linux_gnu=/usr/lib/aarch64-linux-gnu/pkgconfig OPENSSL_NO_VENDOR=1
