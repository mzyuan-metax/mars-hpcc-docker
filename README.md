# mars-hpcc-docker

> Chinese version: [README_CN.md](README_CN.md)

## Overview

Build & release repository for Mars HTHPCC AI inference images. One directory per image to be
built and released; each directory holds that image's Dockerfile, build script, component
manifest, and ops conventions (README.md + AGENTS.md). All images are built offline on
air-gapped build machines (Mars GPU real hardware), then exported and pushed to the image
registry following naming conventions.

> This repository is a self-built image build repo (not a single-upstream port); images target
> the Mars HTHPCC stack (SDK `hpcc3.10.2.6`).
> Image version lines and full image addresses: see "Release Status" below and
> [AGENTS.md](AGENTS.md).

## Features

**Supported images**:

- `vllm-mars` — vLLM inference image (host vllm + vllm_mars + hcoplib + torch-mars)
- `vllm-omni-mars` — multimodal Omni image (vllm-mars base + vllm_omni stack, supports t2i diffusion generation)
- `sglang-mars` — SGLang inference image (sglang + flashinfer compat layer + cu-bridge runtime JIT)
- `llamacpp-mars` — llama.cpp image (native C++ stack, no python/torch dependency)

**Not supported / known limits**:

- `sglang-omni-mars` (omni / speech / TTS multistage runtime) — shelved (needs sglang 1.0.0 base and several dependency version gaps resolved; see [AGENTS.md](AGENTS.md))
- Images ship user-space drivers only; the host must have the matching Mars kernel driver installed
- sglang images need specific deployment flags (`--attention-backend triton --disable-cuda-graph --skip-server-warmup`)

**Image capability & validation**:

| Image | Role | On-card validation |
|---|---|---|
| vllm-mars | vLLM LLM inference | Qwen3.5-4B generation e2e |
| vllm-omni-mars | multimodal + diffusion generation | MiniMax-H3-Image t2i e2e |
| sglang-mars | SGLang LLM inference | Qwen3.5-4B /generate + /v1/chat/completions e2e |
| llamacpp-mars | native C++ inference | Qwen3.5-2B GGUF inference e2e |

## Build

Prerequisites: air-gapped build machine (Mars GPU real hardware) + offline artifacts (driver/SDK installers, prebuilt wheels, conda Python environment, base image offline packages); full artifact manifest and real-machine notes in [AGENTS.md](AGENTS.md).

```bash
cd <image-dir>   # vllm-mars / vllm-omni-mars / sglang-mars / llamacpp-mars
bash build.sh   # produces registry.cn-shanghai.aliyuncs.com/insi-tech/<framework>:<tag>
```

Full build environment, artifacts, and process in [AGENTS.md](AGENTS.md).

## Validation

```bash
# GPU smoke (device-node form; Mars platform does not use --gpus)
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g <image> python -c "
import torch; assert torch.cuda.is_available()
x = torch.randn(256,256,device='cuda'); print(float((x@x).sum()))"
```

Test conditions: Mars GPU real hardware; per-image gates (import probe + generation e2e) and per-item validation data in [AGENTS.md](AGENTS.md) and each image directory's AGENTS.md.

## Run

```bash
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/model:/models/m -p <port>:<port> <image> <launch-cmd>
```

- Demo cases: see each image directory README (sglang: `launch_server` + `/generate`; vllm-omni: diffusion t2i; llamacpp: `llama-cli` / `llama-server`)
- Models: Qwen3.5-4B (sglang/vllm validation), Qwen3.5-2B GGUF (llamacpp validation), MiniMax-H3-Image (omni diffusion validation)
- sglang deployment flags in its README (`--attention-backend triton --disable-cuda-graph --skip-server-warmup`)

## Release Status

Images are organized as "one framework, one image directory"; image tag = [framework-version(incl SDK)]-torch-version-python-version-OS-arch-RC-day-time (`RC` prefix = non-official image marker, RC+day-time = build moment). Images are hosted on ACR (`registry.cn-shanghai.aliyuncs.com/insi-tech/`), pullable directly; the host must have the matching Mars kernel driver installed (images ship user-space only). Each released image has a version README (content / launch / service / perf / notes); see the "Image readme" column links.

| Framework | Version / release date | Image readme | Image address |
|---|---|---|---|
| SGLang | 1.0.0 (A3 config)<br>2026-12-30 | [SGLANG-100-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/sglang-mars/SGLANG-100-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC292102` |
| SGLang | 0.5.23 (A3 config)<br>2026-12-29 | [SGLANG-0523-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/sglang-mars/SGLANG-0523-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935` |
| llama.cpp | 1.2.0<br>2026-12-28 | [LLAMACPP-120-RC282013-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/llamacpp-mars/LLAMACPP-120-RC282013-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013` |
| vLLM | 0.36<br>2026-12-27 | [VLLM-036-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/vllm-mars/VLLM-036-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015` |
| llama.cpp | 1.2.0<br>2026-12-22 | [LLAMACPP-120-RC221649-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/llamacpp-mars/LLAMACPP-120-RC221649-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649` |
| SGLang-Omni (omni / speech / TTS runtime) | 0.3.0 (host sglang 1.0.0)<br>2026-12-21 | [SGLANG-OMNI-100-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/sglang-omni-mars/SGLANG-OMNI-100-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-omni-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950` |
| vLLM | 0.35<br>2026-12-20 | [VLLM-035-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/vllm-mars/VLLM-035-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022` |
| vLLM-Omni (multimodal) | 0.35<br>2026-12-20 | [VLLM-OMNI-035-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/vllm-omni-mars/VLLM-OMNI-035-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027` |
| llama.cpp | 1.2.0<br>2026-12-20 | [LLAMACPP-120-RC201015-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/llamacpp-mars/LLAMACPP-120-RC201015-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015` |
| SGLang | 0.5.23 (historical, superseded by RC291935)<br>2026-12-20 | [SGLANG-0523-README](https://github.com/mzyuan-metax/mars-hpcc-docker/blob/main/sglang-mars/SGLANG-0523-README.md) | `registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC201437` |

Usage notes:

1. Image addresses are pullable via `docker pull` directly; digest verification command and expected value in the corresponding version README.
2. Image content, container launch, inference service, perf data, and notes → see the version README linked in the "Image readme" column.
3. SGLang A3-config images (0.5.23 / 1.0.0): auto warmup on launch (zero-arg), first request at warm level; deployment command in each version README.
4. Images marked "historical" are superseded by later images; new deployments should use the latest image of the same framework.
5. On Gitee, image readme links point to GitHub (this repo's Gitee mirror sync).

License & citation: images are built from respective upstream open-source projects (licenses per image directory); build repo naming and release conventions in [AGENTS.md](AGENTS.md).

## Disclaimer

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer.
