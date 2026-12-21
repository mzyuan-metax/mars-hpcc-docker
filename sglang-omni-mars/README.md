# sglang-omni-mars 镜像

Mars HTHPCC GPU（X201）上的 SGLang-Omni 镜像：sglang-omni 0.3.0（多阶段
omni/语音/TTS 服务运行时，Mars 移植线）+ **时代匹配宿主 sglang 1.0.0** +
sglang-kernel + hcoplib + pytorch-mars/triton-mars + HPCC SDK/驱动用户态，
全部离线安装。

> SGLang-Omni 把生成过程拆解为预处理、编码器、自回归引擎、talker、解码器、
> 声码器等异构 stage，由运行时负责 pipeline 拓扑、stage 生命周期、stage 间
> 传输与 OpenAI 兼容服务面（多模态对话、`/v1/audio/speech`、
> `/v1/audio/transcriptions`、`/v1/realtime`）。
> 上游：[sgl-project/sglang-omni](https://github.com/sgl-project/sglang-omni) v0.3.0（Apache-2.0）。

## 镜像全称（当前发布线：sglang-omni 0.3.0 + 宿主 sglang 1.0.0）

```
registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-omni-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC<DDHHMM>
```

> tag 字段说明：**派生镜像规则**——tag 前缀与宿主基座一致（sglang 1.0.0 →
> `1.0.mars3.10.2.6`，去 `.0` 补丁位、`+`→`.`），仅框架名与 RC 时分不同。
> 完整规则见根 README / AGENTS.md。

## 镜像分层（自底向上）

| 层 | 内容 | 版本 |
|----|------|------|
| 基础 | ubuntu:22.04（离线包 docker load） | 22.04 |
| 系统工具 | curl/vim/wget + 运行库（离线 deb） | — |
| Python | conda py3.12（HPCC 官方发行）→ /opt/conda | 3.12 |
| GPU 驱动 | Mars 驱动用户态（`htdriver-install.sh -m umd`） | 3.100.2 |
| SDK | HPCC SDK（`hthpcc-sdk-install.sh -f`）→ /opt/hpcc | 3.10.2.6 |
| 深度学习底座 | pytorch-mars + triton-mars（预编译 wheel） | torch 2.13.0+mars / triton 3.6.0+mars |
| 宿主推理栈 | sglang 1.0.0 + sglang-kernel + hcoplib + flashinfer + 闭包（142 pin） | sglang 1.0.0+mars / kernel 0.4.4 / hcoplib 0.4.17 / transformers 5.19.0 |
| flashinfer 兼容层 | 构建时生成的 stub（sglang 1.0.0 引用比 mars flashinfer 0.2.6 更新的 API） | 见 AGENTS.md |
| 工具链 + shim | gcc/g++/make（triton JIT 必需）+ cu-bridge nvcc shim | — |
| **omni 层** | **sglang-omni 0.3.0 + 增量依赖 22 wheel + pynvml-mars** | sglang-omni 0.3.0+sglang.omni0.3.0.hpcc3.10.2.6 |

**时代匹配硬约束**（vllm-omni 教训）：sglang-omni 0.3.0 线必须配套 **sglang
1.0.0** 宿主（`sglang==1.0.0` pin 由本地版本段 wheel 满足）。因此本镜像**不**
基于已发布的 sglang-mars 0.5.23 镜像，而是同骨架独立构建 1.0.0 基座。

## 构建

```bash
# 构建机（air-gapped；物料见根 AGENTS.md §2 + 本目录 build.sh 头部说明）
cd sglang-omni-mars
bash build.sh
# 产出: registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-omni-mars:<tag>
#       + 本地别名 sglang-omni-mars:dev-ubuntu22.04-amd64
```

omni 增量闭包 = 真机 `sglang-venv`（sglang 1.0.0 + sglang-omni 0.3.0 参考
环境）对 sglang-mars 基线闭包（142 pin）的差集（22 wheel，见
`requirements-omni-delta.txt`）。基线闭包由 build.sh 从
`../sglang-mars/requirements-sglang.txt` 生成（两处覆盖：sglang pin → 1.0.0、
imageio-ffmpeg → 0.5.1）。

## 运行

```bash
# GPU 直通（Mars 平台不用 --gpus，显式设备节点）
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/omni-model:/models/m <镜像> sgl-omni --help
```

- omni 服务面 = `sgl-omni` CLI（console script）+ `omni` sglang serve backend
  插件（`sglang.serve_backends` entry point）；具体 serve 命令依模型/pipeline
  而定（见上游 sglang-omni 文档）。
- 宿主 sglang flags（**1.0.0 CLI**）：`--attention-backend triton
  --disable-decode-cuda-graph --disable-prefill-cuda-graph --skip-server-warmup`
  （注意 `--disable-cuda-graph` 在 sglang 1.0 已移除，改用 decode/prefill 两个
  专用 flag；镜像 ENV 已含版本门禁跳过 + GDN stages + htcc 超时封顶 +
  `SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0`）。
- 镜像内已设 `HF_HUB_OFFLINE=1`、`TRANSFORMERS_OFFLINE=1`（全离线）。

## 验证门禁（发布前必过）

1. **GPU 冒烟**：设备节点版 torch matmul；
2. **导入探针**：容器内 `import sglang`、`import sglang_omni`，版本与 tag 声明
   一致（构建时 sanity 已覆盖 `import sglang_omni`——其顶层导入刻意轻量）；
3. **CLI 挂载**：`sgl-omni --help` 正常退出（console script entry point 就位）；
4. **omni 生成 e2e**：`/v1/chat/completions` 或 `/v1/audio/speech` 真卡输出
   （需 omni/语音模型；**待补**——构建机暂无 omni 模型，见 AGENTS.md）。

## 基座 e2e 验证记录（2026-12-21，RC210950）

真卡 Qwen3.5-4B（hybrid SSM/GDN），宿主 sglang 1.0.0 部署 flags：
`--attention-backend triton --disable-decode-cuda-graph --disable-prefill-cuda-graph
--skip-server-warmup`（镜像 ENV 已含 CC 强制关闭 + GDN stages + 版本门禁跳过 +
htcc 超时封顶 + cu-bridge nvcc shim）：

- 服务器 fired up：模型加载 4.98s（8.71GB）、KV cache 662676 tokens；
- `/generate`：连贯结构化中文答案（finish=stop，47 tokens，首请求 22.7s 含
  triton JIT 服务中编译）；
- `/v1/chat/completions`（enable_thinking:false）："2"（finish=stop，2 tokens）。

这是 **sglang 1.0.0 线在 Mars 上的首次真卡 e2e 验证**（修复链见 AGENTS.md）。

## 已知限制

- 容器内仅用户态驱动；宿主机必须已装配套 Mars 内核驱动；
- **torchcodec 不在闭包**（与验证态 venv 一致）——视频路径休眠；torchaudio
  为 mars 版 2.4.1（上游 pin 2.11.0，API 面以 mars 版为准）；
- nixl/mooncake relay 后端休眠（CUDA-13 专用二进制在 mars 结构性不可装；
  shm/nccl/cuda_ipc 保留）；
- sglang flashinfer 兼容层的 stub 特性（FP4 量化 / TRTLLM MoE / MNNVL 通信等）
  在 mars 不可用（调用抛 NotImplementedError）；核心服务路径不依赖；
- **omni 生成 e2e 待补**：构建机暂无 omni/语音/TTS 模型；模型就位后按上方
  门禁 4 补跑（验证记录入本目录 AGENTS.md）。
