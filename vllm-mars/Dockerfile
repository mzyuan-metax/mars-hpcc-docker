# =============================================================================
# vllm-mars — vLLM inference image for Mars HTHPCC GPU (X201)
#
# Stack (bottom -> top), fully OFFLINE:
#   ubuntu:22.04 (offline base, docker load from tar)
#   + system tools        (offline debs: curl/vim/wget + runtime libs;
#                          apt->aliyun mirror, pip->tsinghua mirror configured)
#   + Python 3.12         (conda, official HPCC distribution -> /opt/conda)
#   + Mars GPU driver     (userspace "umd" mode; kernel driver stays on host)
#   + HPCC SDK            (htgpu_llvm + userspace driver + tools -> /opt/hpcc)
#   + pytorch-mars 2.13   (compiled wheel, + triton-mars 3.6 + pyhtsml)
#   + vllm 0.35 (host, empty build) + vllm_mars 0.35 + hcoplib + runtime closure
#
# Big materials are bind-mounted from the build machine (never stored in a
# layer); only small files are COPYed. Build via build.sh.
# =============================================================================
ARG BASE_IMAGE=ubuntu:22.04
FROM ${BASE_IMAGE}

# ---- component versions (override via build.sh --build-arg) ----
ARG HPCC_SDK_VERSION=3.10.2.6
ARG MARS_DRIVER_VERSION=3.100.2
ARG TORCH_VERSION=2.13.0+mars3.10.2.6
ARG TRITON_VERSION=3.6.0+mars3.10.2.6torch2.13
ARG VLLM_VERSION=0.35.0+empty
ARG VLLM_MARS_VERSION=0.35.0+g17de166.hpcc3.10.2.6.torch2.13.0
ARG HCOP_LIB_VERSION=0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13

LABEL org.opencontainers.image.title="vllm-mars" \
      org.opencontainers.image.description="vLLM inference image for Mars HTHPCC GPUs (X201), offline-built" \
      org.opencontainers.image.vendor="insi-tech" \
      com.insi.hpcc-sdk-version="${HPCC_SDK_VERSION}" \
      com.insi.mars-driver-version="${MARS_DRIVER_VERSION}" \
      com.insi.torch-version="${TORCH_VERSION}" \
      com.insi.triton-version="${TRITON_VERSION}" \
      com.insi.vllm-version="${VLLM_VERSION}" \
      com.insi.vllm-mars-version="${VLLM_MARS_VERSION}" \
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
# context via stage_materials.sh.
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

# ---- 6) vllm host + vllm_mars plugin + hcoplib + full runtime closure ----
# xcb libs: torchcodec video decode loader deps (kept out of the wheel closure)
COPY requirements-image.txt /tmp/requirements-image.txt
COPY xcb-libs/ /opt/xcb-libs/
ENV LD_LIBRARY_PATH=/opt/conda/lib/python3.12/site-packages/torch/lib:/opt/xcb-libs:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib
RUN --mount=type=bind,src=${WHEELS_DIR},dst=/mnt/wheels,ro \
    pip install --no-index --find-links /mnt/wheels --no-deps -r /tmp/requirements-image.txt

# ---- 7) toolchain + media libs ----------------------------------------------
# triton-mars JIT-compiles host C modules at runtime (vllm mars kernels path)
# → a C compiler is REQUIRED in the image (official HPCC install.sh installs
# build-essential for the same reason). torchvision.io needs libjpeg/libpng.
# Placed AFTER the vllm closure layer so all earlier layers stay cache-stable
# across rebuilds (only this layer + later ones are rebuilt/re-pushed).
COPY debs-toolchain/ /tmp/debs-toolchain/
RUN set -eux; \
    dpkg -i /tmp/debs-toolchain/*.deb; \
    dpkg --configure -a; \
    rm -rf /tmp/debs-toolchain

# ---- 8) offline serving defaults + build-time sanity check (no GPU needed) --
ENV HF_HUB_OFFLINE=1 \
    TRANSFORMERS_OFFLINE=1 \
    VLLM_USE_RUST_FRONTEND=0 \
    LD_LIBRARY_PATH=/opt/conda/lib/python3.12/site-packages/torch/lib:/opt/xcb-libs:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib:/opt/hpcc/ffmpeg/lib:/opt/hpcc/ffmpeg/thirdparty/lib

RUN python -c "import torch; print('torch', torch.__version__)" && \
    python -c "import vllm; print('vllm import ok (no-GPU)', vllm.__version__)" && \
    python -c "from importlib.metadata import version, entry_points; \
print('vllm_mars', version('vllm_mars')); \
print('hcoplib', version('hcoplib')); \
print('vllm.platform_plugins:', [str(e.name) for e in entry_points(group='vllm.platform_plugins')])"

# Deploy example (mount weights + GPUs):
#   docker run --gpus all -v /path/model:/models/m -p 8000:8000 <image> \
#     vllm serve /models/m --served-model-name m --tensor-parallel-size 2 \
#       --trust-remote-code --max-model-len 4096 --gpu-memory-utilization 0.92
CMD ["bash"]
