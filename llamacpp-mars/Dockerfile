# =============================================================================
# llamacpp-mars — llama.cpp inference image for Mars HTHPCC GPU (X201)
#
# Stack (bottom -> top), fully OFFLINE:
#   ubuntu:22.04 (offline base, docker load from tar)
#   + system tools        (offline debs: curl/vim/wget + runtime libs;
#                          apt->aliyun mirror configured)
#   + Mars GPU driver     (userspace "umd" mode; kernel driver stays on host)
#   + HPCC SDK            (runtime libs -> /opt/hpcc; compat symlink
#                          /opt/hpcc-3.10.2 for the binaries' RPATH)
#   + llama.cpp 1.2.0     (prebuilt binaries, GGML_USE_HIP+GGML_USE_HPCC shim,
#                          cu-bridge CMake build; /opt/llama)
#
# NO python/torch/conda: llama.cpp is a native C++ stack — the image is lean
# (SDK runtime, no conda). A gcc/g++/make toolchain IS included (packaging
# spec 2026-12-23: images ship a self-compilable environment).
# Binaries are prebuilt on the build machine (mars/build_cmake.sh path);
# build.sh stages build-cmake/bin into the context.
# =============================================================================
ARG BASE_IMAGE=ubuntu:22.04
FROM ${BASE_IMAGE}

# ---- component versions (override via build.sh --build-arg) ----
ARG HPCC_SDK_VERSION=3.10.2.6
ARG MARS_DRIVER_VERSION=3.100.2
ARG LLAMA_VERSION=1.2.0

LABEL org.opencontainers.image.title="llamacpp-mars" \
      org.opencontainers.image.description="llama.cpp inference image for Mars HTHPCC GPUs (X201), offline-built" \
      org.opencontainers.image.vendor="insi-tech" \
      com.insi.hpcc-sdk-version="${HPCC_SDK_VERSION}" \
      com.insi.mars-driver-version="${MARS_DRIVER_VERSION}" \
      com.insi.llama-version="${LLAMA_VERSION}"

ENV DEBIAN_FRONTEND=noninteractive

# ---- 1) system tools: offline debs + apt aliyun mirror ----------------------
COPY debs/ /tmp/debs/
RUN set -eux; \
    dpkg -i /tmp/debs/*.deb; \
    dpkg --configure -a; \
    rm -rf /tmp/debs; \
    sed -i \
      -e 's|http://archive.ubuntu.com/ubuntu/|https://mirrors.aliyun.com/ubuntu/|g' \
      -e 's|http://security.ubuntu.com/ubuntu/|https://mirrors.aliyun.com/ubuntu/|g' \
      -e 's|http://ports.ubuntu.com/ubuntu-ports/|https://mirrors.aliyun.com/ubuntu-ports/|g' \
      /etc/apt/sources.list

# ---- 2) Mars GPU driver, userspace only (kernel driver stays on host) ----
ARG DRIVER_RUN=materials/mars-driver.run
RUN --mount=type=bind,src=${DRIVER_RUN},dst=/tmp/mars-driver.run,ro \
    set -eux; \
    bash /tmp/mars-driver.run --accept --target /tmp/mars-driver --noexec --nodiskspace; \
    bash /tmp/mars-driver/htdriver-install.sh -m umd; \
    rm -rf /tmp/mars-driver
ENV PATH=/opt/htdriver/bin:${PATH} \
    LD_LIBRARY_PATH=/opt/htdriver/lib:${LD_LIBRARY_PATH}

# ---- 3) HPCC SDK (runtime libs) + compat symlink for binary RPATH ----
# The prebuilt binaries carry RPATH /opt/hpcc-3.10.2/lib (build-machine SDK
# layout); the in-image install prefix is /opt/hpcc → add the compat symlink.
ARG SDK_DIR=materials/hpcc-sdk
RUN --mount=type=bind,src=${SDK_DIR},dst=/mnt/sdk,ro \
    set -eux; \
    /mnt/sdk/hthpcc-sdk-install.sh -f; \
    echo /opt/hpcc/lib             >  /etc/ld.so.conf.d/hpcc.conf; \
    echo /opt/hpcc/htgpu_llvm/lib >> /etc/ld.so.conf.d/hpcc.conf; \
    ldconfig; \
    [ -e /opt/hpcc-3.10.2 ] || ln -s /opt/hpcc /opt/hpcc-3.10.2

ENV HPCC_PATH=/opt/hpcc \
    PATH=/opt/llama:/opt/htdriver/bin:/opt/hpcc/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    LD_LIBRARY_PATH=/opt/llama:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib

# ---- 3.5) toolchain: self-compilable environment (packaging spec 2026-12-23) --
# gcc/g++/make + libc6-dev + image/media libs; same source as vllm/sglang
# (debs-toolchain, staged by build.sh). Placed after the heavy driver/SDK
# layers so those stay BuildKit-cached across rebuilds.
COPY debs-toolchain/ /tmp/debs-toolchain/
RUN set -eux; \
    dpkg -i /tmp/debs-toolchain/*.deb; \
    dpkg --configure -a; \
    rm -rf /tmp/debs-toolchain

# Default working directory (packaging spec 2026-12-23): containers start here.
WORKDIR /workspace

# ---- 4) llama.cpp prebuilt binaries (llama-cli/server/bench/quantize + libggml*) ----
COPY llama-bin/ /opt/llama/

# ---- 5) build-time sanity check (no GPU needed) ----
RUN llama-cli --version

# GPU runtime (device nodes per host; 2×X201 example):
#   docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
#     --shm-size=16g -v /path/models:/models <image> \
#     llama-server -m /models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q4_K_M.gguf \
#       -ngl 99 --host 0.0.0.0 --port 8080 -c 4096
# Model note: -m must point at a concrete .gguf FILE (dirs are not scanned,
# except sharded model-XXXXX-of-YYYYY.gguf).
CMD ["bash"]
