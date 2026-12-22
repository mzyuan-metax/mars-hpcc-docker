# AGENTS.md — sglang-omni-mars 镜像构建细则

> 通用流程/物料/推送见根 `AGENTS.md`；宿主 sglang 栈细节见 `../sglang-mars/AGENTS.md`。
> 本文件只记录 sglang-omni 镜像特有事项。

## 1. 构建决策记录

- **时代匹配硬约束（vllm-omni 教训）**：sglang-omni 0.3.0 线必须配套
  **sglang 1.0.0** 宿主（wheel METADATA `sglang==1.0.0` pin；`platforms/`
  包装 `sglang.srt.platforms`、relay 面依赖宿主 srt API）。因此本镜像**不**
  基于已发布的 sglang-mars 0.5.23 镜像（API 时代不符），而是同骨架（debs/
  conda/驱动/SDK/torch 层与 sglang-mars Dockerfile 逐字一致 → BuildKit 层复用）
  独立构建 sglang 1.0.0 基座 + omni 层。
- **宿主基座 = sglang 1.0.0 线**：wheel 在物料 `sglang-wheels/`（与 0.5.23 同
  目录共存，find-links 按 requirements pin 选择）；基线闭包 = sglang-mars 的
  142 pin（本就源自 sglang 1.0.0 时代的 sglang-venv 差集），build.sh 生成时
  一处覆盖：`sglang` pin → `1.0.0+mars3.10.2.6`。`imageio-ffmpeg` 0.8.2→0.5.1
  的降级**不在基线做**（基线 wheelhouse 只有 0.8.2）——由增量步骤（Dockerfile
  7.6，omni wheel 目录 + delta requirements pin 0.5.1）降级安装。
- **宿主修复全套继承**（sglang-mars 已验证）：flashinfer 兼容层生成器
  （sglang 1.0.0 引用面 58 模块/197 处，比 0.5.23 的 52/169 更大，同一生成器
  覆盖）、cu-bridge nvcc shim、ENV `SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1` /
  `SGLANG_GDN_CHUNK_H_NUM_STAGES=1` / `HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3`。
- **omni 增量闭包 = 真机 sglang-venv 差集**：venv（170 包）= sglang 1.0.0 +
  sglang-omni 0.3.0 参考环境。对 sglang-mars 基线（142 pin）差集 = 22 wheel
  （`requirements-omni-delta.txt`）+ sglang-omni 本体 + pynvml-mars。
  venv 未装的 omni METADATA 依赖（librosa/numba/s3prl/openai-whisper/silero/
  librosa 等）= 上游 pin 原样保留但参考环境未启用 → **不装**（与 venv 等价；
  相应模型路径休眠）。torchcodec 同理不在闭包（视频路径休眠）。
- **pynvml-mars 安装顺序**：nvidia-ml-py（delta 内）先装，pynvml-mars 后装
  覆盖 `pynvml.py`（libhtsml 支撑的 NVML drop-in）——与验证态 venv 布局一致
  （venv 的 pynvml.py 即 mars 版）。顺序颠倒会导致 `import pynvml` 落到
  NVIDIA 版（mars 上无 libnvidia-ml）。
- **sglang_omni 顶层导入刻意轻量**（上游设计：`__init__` 不加载完整 pipeline
  运行时）——`import sglang_omni` 零依赖即可通过（scratch 容器实证），构建时
  sanity 可安全包含；深度导入（serve/pipeline）按需加载各自依赖。
- **宿主 1.0.0 的 CUDA graph flags 改名**：`--disable-cuda-graph` 在 sglang
  1.0 已移除 → `--disable-decode-cuda-graph --disable-prefill-cuda-graph`
  （0.5.x 线仍是旧名）。镜像 ENV 不变（GDN/skip-check/htcc-timeout 沿用）。
- **ENV `SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0`（1.0.0 必需）**：sglang 1.0.0
  的 `is_confidential_compute()` 在模型加载热路径（`is_pin_memory_available` →
  `device_loading_context`）无守护地探测 NVML 机密计算设置；pynvml-mars 清洁室
  适配未携带 CC API 面（`c_nvmlSystemConfComputeSettings_v1_t` /
  `NVMLError_NotSupported` / `nvmlSystemGetConfComputeSettings`）→ AttributeError
  崩调度器。强制 CC=0 是 sglang 官方逃生口，且 CC 是 NVIDIA Hopper+ 特性、
  mars 上语义本就不适用。（备选修复 = 扩展 pynvml-mars API 面，见踩坑 5。）
- **tag 前缀 = 宿主版本**（派生镜像规则，同 vllm-omni-mars 先例）：
  `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC<DDHHMM>`；
  sglang-omni 版本（0.3.0）由 LABEL `com.insi.sglang-omni-version` + 台账承载。

## 2. 本镜像踩坑记录

1. **`wheel pack` 的参数是父目录不是 dist-info**：从 venv 重打包 wheel 时
   `wheel pack <dir>` 要求 `<dir>` 内含 `*.dist-info`（RECORD 文件相对 `<dir>`
   解析）——直接传 dist-info 路径报 "No .dist-info directories found"。
   本镜像 22 个增量最终改走**工作机 pip download**（cp312 / manylinux
   多平台 tag，全部命中 PyPI 标准 wheel）——比 venv 重打包更标准、零平台风险。
2. **nvidia-ml-py 与 pynvml-mars 同供 `pynvml` 模块**：后装者覆盖 `pynvml.py`。
   必须保证 pynvml-mars 最后装（Dockerfile 步骤 7.6 的安装顺序即为此）。
3. **imageio-ffmpeg 版本倒挂**：基线闭包 0.8.2，omni/venv 要 0.5.1——delta
   requirements 显式 pin 0.5.1（pip --no-deps 下降级安装覆盖）。
4. **pynvml-mars CC API 面缺口（1.0.0 崩调度器）**：sglang 1.0.0 引用
   `pynvml.c_nvmlSystemConfComputeSettings_v1_t` / `NVMLError_NotSupported`
   （nvidia-ml-py 13.620.70 亦无此类——sglang 期望更老版本或 NVIDIA 完整版
   pynvml）；pynvml-mars 清洁室适配未覆盖 → `is_confidential_compute()` 无守护
   崩溃。**规避**：ENV `SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0`（官方逃生口，
   已入镜像）。**根治方向**（未做）：扩展 pynvml-mars——`NVMLError_NotSupported`
   错误类 + `c_nvmlSystemConfComputeSettings_v1_t`（ctypes.Structure，字段
   version/environment/ccFeature/devToolsMode/multiGpuMode）+
   `nvmlSystemGetConfComputeSettings`（抛 NVMLError_NotSupported——真实 NVML
   非 CC 硬件同款行为）+ `NVML_CC_SYSTEM_*` 常量 + `_nvmlCheckReturn`。
   注意结构体必须是 ctypes.Structure（sglang 用 `byref()` 传参）。
5. **GPU 争用下 1.0.0 调度器卡 `Stream.__new__`**：机器上有其他 GPU 负载
   （llama-server 等）时，sglang 1.0.0 调度器在 `ModelRunner.__init__` 的
   `torch.cuda.Stream()` 处 ringbuf 创建忙重试（htkw -110 模式，同根 AGENTS
   §7.1）——py-spy 实证。验证前 `ht-smi` 确认目标卡空闲；勿与他人负载抢卡。
6. 通用坑（离线构建/tag/推送/GPU）同根 AGENTS.md 与 sglang-mars/AGENTS.md。

## 3. 组件版本矩阵（2026-12-20）

| 组件 | 版本 | 备注 |
|------|------|------|
| ubuntu | 22.04 | 离线包 |
| HPCC SDK | 3.10.2.6 | 全量安装 |
| Mars 驱动 | 3.100.2 | umd |
| torch / triton | 2.13.0+mars / 3.6.0+mars | cp312 |
| **sglang（宿主）** | **1.0.0+mars3.10.2.6** | 时代匹配（omni 0.3.0 线要求） |
| sglang-kernel | 0.4.4+mars3.10.2.6.torch2.13.0 | 纯 Python API 层 |
| hcoplib | 0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13 | 算子底座 |
| flashinfer | 0.2.6+mars3.10.2.6torch2.13 | + 构建时兼容层 stub |
| transformers | 5.19.0 | 与宿主 sglang 线一致 |
| **sglang-omni** | **0.3.0+sglang.omni0.3.0.hpcc3.10.2.6** | 纯 Python wheel（mzyuan-metax/sglang-omni-mars v0.3.0） |
| omni 增量 | 22 wheel | requirements-omni-delta.txt（venv 差集） |
| pynvml-mars | 13.620.70+pynvml13.620.70.hpcc3.10.2.6 | libhtsml 支撑的 NVML drop-in |
| torchaudio | 2.4.1+mars | 基线闭包内（上游 pin 2.11.0，以 mars 版为准） |
| torchcodec | 不在闭包 | 与 venv 一致，视频路径休眠 |

## 4. 发布记录

| 日期 | tag | 构建结果 | 验证 | 推送 |
|------|-----|----------|------|------|
| 2026-12-20 | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC202213` | ✅ 构建成功（32.1GB 磁盘/11GB 内容；sglang 1.0.0 基座 + omni 层 + 兼容层 45 stub） | ✅ 非 GPU 探针全绿（GPU matmul/import sglang+sglang_omni/版本/pynvml-mars/sgl-omni CLI）；❌ 基座 e2e 两处阻塞（CC 探测崩溃→ENV 修复；GPU 争用 ringbuf -110） | ⏸ 任务暂停（用户指示） |
| 2026-12-21 | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950` | ✅ 重建（RC202213 + `SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0` ENV + 1.0.0 CLI flag 文档） | ✅ 非 GPU 探针全绿（CC_ENV=0/GDN=1/SKIP=1、版本、pynvml-mars、CLI）；基座 e2e 待 GPU 空闲补跑 | ⏸ 任务暂停（用户指示，2026-12-21） |
| 2026-12-21 | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950`（e2e 补跑） | 同镜像（GPU 空闲后验证） | ✅ **基座 e2e 通过**（sglang 1.0.0 线首次真卡验证）：服务器 fired up（模型 4.98s/8.71GB、KV 662676 tokens）；`/generate` 连贯答案（finish=stop，47 tok，首请求 22.7s 含 triton JIT）；`/v1/chat/completions`（enable_thinking:false）"2"（finish=stop，2 tok） | ✅ **已发布 ACR**（digest sha256:39bedc23...，2026-12-22 10:39；18 层中 17 层为断点续传命中，仅 6.03GB 层重传） |

**恢复要点（暂停时状态）**：镜像 RC210950 在真机 docker（`sglang-omni-mars:dev-ubuntu22.04-amd64`）；
恢复时先 `ht-smi` 确认目标卡空闲（当时被 llama-server 双卡 100% CPU 负载阻塞，ringbuf -110），
然后跑基座 e2e（Qwen3.5-4B，`--attention-backend triton --disable-decode-cuda-graph
--disable-prefill-cuda-graph --skip-server-warmup`）→ 通过后 docker save → 传输 → crane push。

## 5. 验证状态（对齐 sglang-omni-mars 仓库 AGENTS §6 门禁）

- [x] 构建时 sanity：`import sglang_omni`（零依赖轻量导入，scratch 实证）+
      torch/sglang/sglang-kernel/sglang-omni/transformers/hcoplib 版本打印
- [x] 真机探针（RC202213）：GPU matmul ✓；`import sglang` + `import sglang_omni` ✓
      （版本全对）；pynvml(mars) 在位 ✓；`sgl-omni --help` CLI 挂载 RC=0 ✓
- [x] 宿主基座 e2e（RC210950，2026-12-21 GPU 空闲后补跑通过）：sglang 1.0.0
      基座服务器启动（Qwen3.5-4B，triton backend）——**1.0.0 线首次真卡验证**。
      服务器 fired up（模型 4.98s/8.71GB、KV 662676 tokens）；`/generate` 连贯
      答案（finish=stop，47 tok，首请求 22.7s 含 triton JIT 服务中编译）；
      `/v1/chat/completions`（enable_thinking:false）"2"（finish=stop，2 tok）。
      修复链：flashinfer 兼容层（45 stub）+ GDN stages=1 + nvcc shim +
      `SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0`（踩坑 4）+ 1.0.0 CLI flag 改名 +
      GPU 空闲窗口（踩坑 5：llama-server 负载阻塞 11.5h，结束后 ringbuf 自愈）
- [ ] omni 生成 e2e：`/v1/chat/completions` 或 `/v1/audio/speech`（构建机暂无
      omni/语音模型——待模型就位）
- [ ] 单测：上游 tests（accelerator/multi_gpu/benchmark 标记排除）——待做
