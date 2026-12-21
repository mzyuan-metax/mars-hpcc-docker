# =============================================================================
# sglang-omni-mars — SGLang-Omni (multi-stage omni/voice/TTS serving runtime)
# image for Mars HTHPCC GPU (X201)
#
# Stack (bottom -> top), fully OFFLINE:
#   ubuntu:22.04 (offline base, docker load from tar)
#   + system tools        (offline debs: curl/vim/wget + runtime libs;
#                          apt->aliyun mirror, pip->tsinghua mirror configured)
#   + Python 3.12         (conda, official HPCC distribution -> /opt/conda)
#   + Mars GPU driver     (userspace "umd" mode; kernel driver stays on host)
#   + HPCC SDK            (htgpu_llvm + userspace driver + tools -> /opt/hpcc)
#   + pytorch-mars 2.13   (compiled wheel, + triton-mars 3.6 + pyhtsml)
#   + sglang 1.0.0 + sglang-kernel + hcoplib + flashinfer + runtime closure
#     (era-matched host: the sglang-omni 0.3.0 line requires sglang 1.0.0)
#   + flashinfer mars-compat stubs (generated at build time; sglang 1.0.0
#     references newer flashinfer APIs than the mars 0.2.6 build provides)
#   + sglang-omni 0.3.0 + omni dependency delta (22 wheels + pynvml-mars)
#
# Skeleton layers (steps 1-5) are byte-identical to sglang-mars/Dockerfile so
# BuildKit can reuse cached layers when building on the same machine.
# The omni delta closure = diff of the real-machine sglang-venv (the
# sglang 1.0.0 + sglang-omni 0.3.0 reference environment) against the
# sglang-mars base closure (142 pins).
# =============================================================================
ARG BASE_IMAGE=ubuntu:22.04
FROM ${BASE_IMAGE}

# ---- component versions (override via build.sh --build-arg) ----
ARG HPCC_SDK_VERSION=3.10.2.6
ARG MARS_DRIVER_VERSION=3.100.2
ARG TORCH_VERSION=2.13.0+mars3.10.2.6
ARG TRITON_VERSION=3.6.0+mars3.10.2.6torch2.13
ARG SGLANG_VERSION=1.0.0+mars3.10.2.6
ARG SGLANG_KERNEL_VERSION=0.4.4+mars3.10.2.6.torch2.13.0
ARG HCOP_LIB_VERSION=0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13
ARG SGLANG_OMNI_VERSION=0.3.0+sglang.omni0.3.0.hpcc3.10.2.6

LABEL org.opencontainers.image.title="sglang-omni-mars" \
      org.opencontainers.image.description="SGLang-Omni multi-stage omni/voice/TTS serving runtime image for Mars HTHPCC GPUs (X201), offline-built" \
      org.opencontainers.image.vendor="insi-tech" \
      com.insi.hpcc-sdk-version="${HPCC_SDK_VERSION}" \
      com.insi.mars-driver-version="${MARS_DRIVER_VERSION}" \
      com.insi.torch-version="${TORCH_VERSION}" \
      com.insi.triton-version="${TRITON_VERSION}" \
      com.insi.sglang-version="${SGLANG_VERSION}" \
      com.insi.sglang-kernel-version="${SGLANG_KERNEL_VERSION}" \
      com.insi.hcoplib-version="${HCOP_LIB_VERSION}" \
      com.insi.sglang-omni-version="${SGLANG_OMNI_VERSION}"

ENV DEBIAN_FRONTEND=noninteractive \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1

# ---- 1) system tools: offline debs + apt aliyun mirror + pip tsinghua mirror --
COPY debs/ /tmp/debs/
RUN set -eux; \
    dpkg -i /tmp/debs/*.deb; \
    dpkg --configure -a; \
    rm -rf /tmp/debs; \
    sed -i \
      -e 's|http://archive.ubuntu.com/ubuntu/|https://mirrors.aliyun.com/ubuntu/|g' \
      -e 's|http://security.ubuntu.com/ubuntu/|https://mirrors.aliyun.com/ubuntu/|g' \
      -e 's|http://ports.ubuntu.com/ubuntu-ports/|https://mirrors.aliyun.com/ubuntu-ports/|g' \
      /etc/apt/sources.list; \
    printf '[global]\nindex-url = https://pypi.tuna.tsinghua.edu.cn/simple\n' > /etc/pip.conf

# ---- 2) Python 3.12 (conda, official HPCC distribution) ----
# NOTE: bind-mount sources are build-context-relative (BuildKit does not
# resolve host-absolute paths here); build.sh stages materials into the
# context before building.
ARG CONDA_TAR=materials/conda-py312-x86_64.tar
RUN --mount=type=bind,src=${CONDA_TAR},dst=/tmp/conda.tar,ro \
    tar -C /opt -xf /tmp/conda.tar
ENV PATH=/opt/conda/bin:${PATH}

# ---- 3) Mars GPU driver, userspace only (kernel driver stays on host) ----
ARG DRIVER_RUN=materials/mars-driver.run
RUN --mount=type=bind,src=${DRIVER_RUN},dst=/tmp/mars-driver.run,ro \
    set -eux; \
    bash /tmp/mars-driver.run --accept --target /tmp/mars-driver --noexec --nodiskspace; \
    bash /tmp/mars-driver/htdriver-install.sh -m umd; \
    rm -rf /tmp/mars-driver
ENV PATH=/opt/htdriver/bin:${PATH} \
    LD_LIBRARY_PATH=/opt/htdriver/lib:${LD_LIBRARY_PATH}

# ---- 4) HPCC SDK (llvm compiler + userspace driver + tools) ----
ARG SDK_DIR=materials/hpcc-sdk
RUN --mount=type=bind,src=${SDK_DIR},dst=/mnt/sdk,ro \
    set -eux; \
    /mnt/sdk/hthpcc-sdk-install.sh -f; \
    echo /opt/hpcc/lib             >  /etc/ld.so.conf.d/hpcc.conf; \
    echo /opt/hpcc/htgpu_llvm/lib >> /etc/ld.so.conf.d/hpcc.conf; \
    ldconfig

ENV HPCC_PATH=/opt/hpcc \
    HPCC_CLANG_PATH=/opt/hpcc/htgpu_llvm/bin \
    PATH=/opt/conda/bin:/opt/htdriver/bin:/opt/hpcc/bin:/opt/hpcc/htgpu_llvm/bin:/opt/hpcc/ompi/bin:/opt/hpcc/ucx/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    LD_LIBRARY_PATH=/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib

# ---- 5) pytorch-mars 2.13 + triton-mars (compiled wheels) + pyhtsml ----
ARG WHEELS_DIR=wheels
RUN --mount=type=bind,src=${WHEELS_DIR},dst=/mnt/wheels,ro \
    set -eux; \
    pip install --no-index --no-deps --find-links /mnt/wheels \
        "torch==${TORCH_VERSION}" "triton==${TRITON_VERSION}"; \
    if ls /opt/hpcc/share/htsml/pyhtsml-*.whl >/dev/null 2>&1; then \
        pip install --no-index --no-deps /opt/hpcc/share/htsml/pyhtsml-*.whl; \
    fi

# ---- 6) sglang host stack (era-matched: 1.0.0 line) ---------------------------
# requirements-omni-base.txt is generated by build.sh from
# ../sglang-mars/requirements-sglang.txt (single source of truth) with one
# override: sglang pin -> ${SGLANG_VERSION} (era match: sglang-omni 0.3.0
# requires sglang 1.0.0). The imageio-ffmpeg 0.8.2 -> 0.5.1 downgrade is
# handled in step 7.6 (the 0.5.1 wheel lives in the omni delta dir).
COPY requirements-omni-base.txt /tmp/requirements-omni-base.txt
ARG SGLANG_WHEELS_DIR=sglang-wheels-stage
RUN --mount=type=bind,src=${SGLANG_WHEELS_DIR},dst=/mnt/wheels,ro \
    pip install --no-index --find-links /mnt/wheels --no-deps -r /tmp/requirements-omni-base.txt

# ---- 6.5) flashinfer mars-compat stubs ---------------------------------------
# sglang 1.0.0 eagerly references flashinfer APIs (submodules + top-level
# symbols) newer than the mars flashinfer 0.2.6 build provides. The generator
# creates import-compatible stubs (callable/subclassable/decorator; real
# usage raises NotImplementedError — those features are unsupported on mars
# anyway). Runs at build time against the installed flashinfer; idempotent.
COPY make_flashinfer_mars_compat.py /tmp/make_flashinfer_mars_compat.py
RUN python3 /tmp/make_flashinfer_mars_compat.py && rm -f /tmp/make_flashinfer_mars_compat.py

# ---- 7) toolchain + media libs ----------------------------------------------
# triton-mars JIT-compiles host C modules at runtime (sglang kernel paths)
# → a C compiler is REQUIRED in the image. Media libs for IO extensions.
COPY debs-toolchain/ /tmp/debs-toolchain/
RUN set -eux; \
    dpkg -i /tmp/debs-toolchain/*.deb; \
    dpkg --configure -a; \
    rm -rf /tmp/debs-toolchain

# ---- 7.5) cu-bridge nvcc shim for sglang-kernel JIT -------------------------
# sglang-kernel JIT-compiles some kernels (sgl_kernel_jit_*) at runtime via
# <CUDA_HOME>/bin/nvcc. Mars has no NVIDIA nvcc; the SDK's cu-bridge provides
# `cucc` (nvcc-flag-compatible, targets htcc). The shim exposes cucc as nvcc
# so sglang's JIT toolchain finds a working device compiler.
COPY cu-bridge-nvcc.sh /usr/local/cuda/bin/nvcc
RUN chmod +x /usr/local/cuda/bin/nvcc

# ---- 7.6) sglang-omni + omni dependency delta --------------------------------
# Delta = 22 wheels (diff of the real-machine sglang-venv reference env vs the
# sglang-mars base closure) + pynvml-mars + sglang-omni itself.
# ORDER MATTERS: pynvml-mars installs AFTER nvidia-ml-py (delta) so the Mars
# pynvml.py (libhtsml-backed drop-in) wins — same layout as the verified venv.
COPY requirements-omni-delta.txt /tmp/requirements-omni-delta.txt
ARG OMNI_WHEELS_DIR=omni-wheels-stage
RUN --mount=type=bind,src=${OMNI_WHEELS_DIR},dst=/mnt/omni,ro \
    set -eux; \
    pip install --no-index --find-links /mnt/omni --no-deps -r /tmp/requirements-omni-delta.txt; \
    pip install --no-index --no-deps /mnt/omni/pynvml_mars-*.whl; \
    pip install --no-index --no-deps /mnt/omni/sglang_omni-*.whl

# ---- 8) offline serving defaults + build-time sanity check (no GPU needed) --
# SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK / SGLANG_GDN_CHUNK_H_NUM_STAGES /
# HTCC_TOOLCHAIN_PROGRAM_TIMEOUT: same rationale as sglang-mars (see
# sglang-mars/AGENTS.md §1 flags); inherited by the omni host stack.
# SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0: sglang 1.0.0's is_confidential_compute()
#   probes NVML confidential-compute settings (an NVIDIA Hopper+ feature, N/A on
#   mars) and the pynvml-mars clean-room adaptation does not carry the CC API
#   surface (c_nvmlSystemConfComputeSettings_v1_t / NVMLError_NotSupported);
#   without this env the unguarded probe crashes the scheduler at model-load
#   time. Forcing CC off is the official sglang escape hatch and semantically
#   correct on mars.
ENV HF_HUB_OFFLINE=1 \
    TRANSFORMERS_OFFLINE=1 \
    SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1 \
    HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3 \
    SGLANG_GDN_CHUNK_H_NUM_STAGES=1 \
    SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0 \
    LD_LIBRARY_PATH=/opt/conda/lib/python3.12/site-packages/torch/lib:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib:/opt/hpcc/ffmpeg/lib:/opt/hpcc/ffmpeg/thirdparty/lib

RUN python -c "import torch; print('torch', torch.__version__)" && \
    python -c "from importlib.metadata import version; \
print('sglang', version('sglang')); \
print('sglang-kernel', version('sglang-kernel')); \
print('sglang-omni', version('sglang-omni')); \
print('transformers', version('transformers')); \
print('hcoplib', version('hcoplib'))" && \
    python -c "import sglang_omni; print('sglang_omni import ok:', sglang_omni.__version__)"

# Deploy example (mount weights + GPU; omni models only):
#   The omni serving surface is the `sgl-omni` CLI (console script) and the
#   `omni` sglang serve backend plugin (sglang.serve_backends entry point).
#   Host sglang flags (sglang 1.0 CLI): --attention-backend triton
#   --disable-decode-cuda-graph --disable-prefill-cuda-graph --skip-server-warmup
#   (NOTE: --disable-cuda-graph was REMOVED in sglang 1.0 — use the two
#   decode/prefill-specific flags instead).
#   docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
#     --shm-size=16g -v /path/omni-model:/models/m <image> sgl-omni --help
CMD ["bash"]
