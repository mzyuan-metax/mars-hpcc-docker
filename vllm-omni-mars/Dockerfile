# =============================================================================
# vllm-omni-mars — multimodal (Omni) stack on top of vllm-mars
#
# Base: the vllm-mars image (same SDK/torch/python/OS line — required:
#       vllm_omni must pair with the era-matched host vllm + vllm_mars).
# Adds: vllm_omni (framework) + vllm_omni_mars (plugin, incl. rank-safe
#       KV-cache patch) + verified closure delta (132 pins from the
#       real-machine omni035 venv, probe + generation e2e passed).
#
# All installs OFFLINE. Build via build.sh.
# =============================================================================
ARG BASE_IMAGE=registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:dev
FROM ${BASE_IMAGE}

ARG VLLM_OMNI_VERSION=0.35.0rc1+hpcc3.10.2.6.torch2.13.0
ARG VLLM_OMNI_MARS_VERSION=0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0

LABEL org.opencontainers.image.title="vllm-omni-mars" \
      org.opencontainers.image.description="Multimodal (Omni) inference image for Mars HTHPCC GPUs, on vllm-mars base" \
      org.opencontainers.image.vendor="insi-tech" \
      com.insi.vllm-omni-version="${VLLM_OMNI_VERSION}" \
      com.insi.vllm-omni-mars-version="${VLLM_OMNI_MARS_VERSION}"

ENV DEBIAN_FRONTEND=noninteractive \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1

COPY requirements-omni.txt /tmp/requirements-omni.txt

# ---- omni framework + mars plugin + verified closure delta ----
# OMNI_WHEELS_DIR (build-context-relative; build.sh stages it) must contain:
# vllm_omni-*.whl, vllm_omni_mars-*.whl (final, with KV-cache patch) and
# every wheel pinned in requirements-omni.txt.
ARG OMNI_WHEELS_DIR=omni-wheels-stage
RUN --mount=type=bind,src=${OMNI_WHEELS_DIR},dst=/mnt/omni,ro \
    set -eux; \
    pip install --no-index --no-deps --find-links /mnt/omni \
        "vllm_omni==${VLLM_OMNI_VERSION}" \
        "vllm_omni_mars==${VLLM_OMNI_MARS_VERSION}"; \
    pip install --no-index --no-deps --find-links /mnt/omni \
        -r /tmp/requirements-omni.txt

# transformers 5.x hub-kernel fetch crashes offline on mars
ENV USE_HUB_KERNELS=NO

# ---- build-time sanity (no GPU needed) ----
RUN python -c "from importlib.metadata import version, entry_points; \
print('vllm_omni', version('vllm_omni')); \
print('vllm_omni_mars', version('vllm_omni_mars')); \
print('vllm', version('vllm')); \
print('vllm_mars', version('vllm_mars')); \
print('vllm_omni.platform_plugins:', [str(e.name) for e in entry_points(group='vllm_omni.platform_plugins')])"

# Deploy example (multimodal model + GPUs):
#   docker run --gpus all -v /path/Qwen-Image:/models/m -p 8000:8000 <image> \
#     vllm serve /models/m --trust-remote-code --max-model-len 4096
CMD ["bash"]
