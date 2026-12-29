# =============================================================================
# sglang-mars — SGLang inference image for Mars HTHPCC GPU (X201)
#
# Stack (bottom -> top), fully OFFLINE:
#   ubuntu:22.04 (offline base, docker load from tar)
#   + system tools        (offline debs: curl/vim/wget + runtime libs;
#                          apt->aliyun mirror, pip->tsinghua mirror configured)
#   + Python 3.12         (conda, official HPCC distribution -> /opt/conda)
#   + Mars GPU driver     (userspace "umd" mode; kernel driver stays on host)
#   + HPCC SDK            (htgpu_llvm + userspace driver + tools -> /opt/hpcc)
#   + pytorch-mars 2.13   (compiled wheel, + triton-mars 3.6 + pyhtsml)
#   + sglang 0.5.23 + sglang-kernel + hcoplib + flashinfer + runtime closure
#   + flashinfer mars-compat stubs (sglang 0.5.x refs newer flashinfer API
#     than the mars 0.2.6 build provides; generated at build time)
#
# Skeleton layers (steps 1-5) are byte-identical to vllm-mars/Dockerfile so
# BuildKit can reuse cached layers when building on the same machine.
# sgl-kernel is a pure-Python API layer; compiled operators come from hcoplib
# (torch.ops.sgl_kernel.* namespace). NO vllm stack here (sglang line pins
# transformers 5.19.0, incompatible with the vllm-mars 0.35 line's 5.25.1).
# =============================================================================
ARG BASE_IMAGE=ubuntu:22.04
FROM ${BASE_IMAGE}

# ---- component versions (override via build.sh --build-arg) ----
ARG HPCC_SDK_VERSION=3.10.2.6
ARG MARS_DRIVER_VERSION=3.100.2
ARG TORCH_VERSION=2.13.0+mars3.10.2.6
ARG TRITON_VERSION=3.6.0+mars3.10.2.6torch2.13
ARG SGLANG_VERSION=0.5.23+mars3.10.2.6
ARG SGLANG_KERNEL_VERSION=0.4.4+mars3.10.2.6.torch2.13.0
ARG HCOP_LIB_VERSION=0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13

LABEL org.opencontainers.image.title="sglang-mars" \
      org.opencontainers.image.description="SGLang inference image for Mars HTHPCC GPUs (X201), offline-built" \
      org.opencontainers.image.vendor="insi-tech" \
      com.insi.hpcc-sdk-version="${HPCC_SDK_VERSION}" \
      com.insi.mars-driver-version="${MARS_DRIVER_VERSION}" \
      com.insi.torch-version="${TORCH_VERSION}" \
      com.insi.triton-version="${TRITON_VERSION}" \
      com.insi.sglang-version="${SGLANG_VERSION}" \
      com.insi.sglang-kernel-version="${SGLANG_KERNEL_VERSION}" \
      com.insi.hcoplib-version="${HCOP_LIB_VERSION}"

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

# ---- 6) sglang stack: sglang + sglang-kernel + hcoplib + flashinfer + closure ----
# requirements-sglang.txt = closure pins validated on the real machine
# (sglang 0.5.23 line; base = torch/triton skeleton above).
COPY requirements-sglang.txt /tmp/requirements-sglang.txt
ARG SGLANG_WHEELS_DIR=sglang-wheels-stage
RUN --mount=type=bind,src=${SGLANG_WHEELS_DIR},dst=/mnt/wheels,ro \
    pip install --no-index --find-links /mnt/wheels --no-deps -r /tmp/requirements-sglang.txt

# ---- 6.5) flashinfer mars-compat stubs ---------------------------------------
# sglang 0.5.x eagerly references flashinfer APIs (submodules + top-level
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

# ---- 8) offline serving defaults + build-time sanity check (no GPU needed) --
# SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK: mars sglang-kernel 0.4.4 / flashinfer
#   0.2.6 are below upstream minimums (0.4.9 / 0.7.2); the mars port guards
#   all vendor paths, so the upstream version gate is skipped (official escape
#   hatch). HTCC_TOOLCHAIN_PROGRAM_TIMEOUT: shared/busy GPUs make htcc GPU
#   probing hang; cap it (standard shared-machine setting).
# SGLANG_GDN_CHUNK_H_NUM_STAGES=1: the GDN (gated delta net / linear attn)
#   chunk kernel `chunk_gated_delta_rule_fwd_kernel_h_blockdim64` needs
#   69632B shared memory at the default num_stages=2, exceeding the Mars X201
#   65536B hard limit (no opt-in beyond 64KB). num_stages=1 halves the
#   pipeline buffers (~38KB) and fits; functional, slightly lower GDN perf.
ENV HF_HUB_OFFLINE=1 \
    TRANSFORMERS_OFFLINE=1 \
    SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1 \
    HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3 \
    SGLANG_GDN_CHUNK_H_NUM_STAGES=1 \
    LD_LIBRARY_PATH=/opt/conda/lib/python3.12/site-packages/torch/lib:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib:/opt/hpcc/ffmpeg/lib:/opt/hpcc/ffmpeg/thirdparty/lib

RUN python -c "import torch; print('torch', torch.__version__)" && \
    python -c "from importlib.metadata import version; \
print('sglang', version('sglang')); \
print('sglang-kernel', version('sglang-kernel')); \
print('transformers', version('transformers')); \
print('hcoplib', version('hcoplib'))"

# Deploy example (mount weights + GPUs):
#   mars notes (A3 config validated e2e 2026-12-29):
#     --attention-backend triton   flashinfer backend needs the newer upstream
#                                  API; mars path = triton-mars kernels
#     --disable-prefill-cuda-graph prefill graph disabled = baseline effective
#                                  state; decode graph capture/replay is
#                                  validated stable on mars (enable with
#                                  --cuda-graph-max-bs-decode 2)
#     startup warmup               prefill_shapes runs automatically at startup
#                                  (default-on, no flag; 64..32K shapes,
#                                  first-request TTFT 13-16x better than cold);
#                                  --skip-server-warmup remains an escape hatch
#                                  on busy shared hosts (cost: first real
#                                  request pays JIT)
#   docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
#     --shm-size=16g -v /path/model:/models/m -p 30000:30000 <image> \
#     python -m sglang.launch_server --model-path /models/m --port 30000 --trust-remote-code \
#       --attention-backend triton --disable-prefill-cuda-graph --cuda-graph-max-bs-decode 2
CMD ["bash"]
