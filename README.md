# mars-hpcc-docker

## 概述

Mars HTHPCC AI 推理镜像的构建与发布仓库。每个需要创建发布的镜像一个目录，目录内包含该镜像的 Dockerfile、构建脚本、组件清单与运维规范（README.md + AGENTS.md）。所有镜像均在 air-gapped 构建机（Mars GPU 真机）上离线构建，再导出并按命名规范推送镜像仓库。

> 本仓库为自研镜像构建仓库（非单一上游项目移植）；镜像面向 Mars HTHPCC 栈（SDK `hpcc3.10.2.6`）。
> 各镜像版本线与完整镜像地址见下方「Release 情况」及 [AGENTS.md](AGENTS.md)。

## 特性

**支持镜像**：

- `vllm-mars` — vLLM 推理镜像（host vllm + vllm_mars + hcoplib + torch-mars）
- `vllm-omni-mars` — 多模态 Omni 镜像（vllm-mars 基座 + vllm_omni 栈，支持 t2i diffusion 生成）
- `sglang-mars` — SGLang 推理镜像（sglang + flashinfer 兼容层 + cu-bridge 运行时 JIT）
- `llamacpp-mars` — llama.cpp 镜像（原生 C++ 栈，无 python/torch 依赖）

**不支持 / 已知限制**：

- `sglang-omni-mars`（omni/语音/TTS 多阶段运行时）— 搁置（需 sglang 1.0.0 基座与多项依赖版本缺口解决，见 [AGENTS.md](AGENTS.md)）
- 镜像内仅用户态驱动；宿主机必须已装配套 Mars 内核驱动
- sglang 镜像需特定部署 flags（`--attention-backend triton --disable-cuda-graph --skip-server-warmup`）

**镜像能力与验证**：

| 镜像 | 定位 | 真卡验证 |
|---|---|---|
| vllm-mars | vLLM LLM 推理 | Qwen3.5-4B 生成 e2e |
| vllm-omni-mars | 多模态 + diffusion 生成 | MiniMax-H3-Image t2i e2e |
| sglang-mars | SGLang LLM 推理 | Qwen3.5-4B /generate + /v1/chat/completions e2e |
| llamacpp-mars | 原生 C++ 推理 | Qwen3.5-2B GGUF 推理 e2e |

## 编译

前置条件：air-gapped 构建机（Mars GPU 真机）+ 离线物料（驱动/SDK 安装包、预编译 wheel、conda Python 环境、基础镜像离线包）；完整物料清单与真机注意事项见 [AGENTS.md](AGENTS.md)。

```bash
cd <镜像目录>   # vllm-mars / vllm-omni-mars / sglang-mars / llamacpp-mars
bash build.sh   # 产出 registry.cn-shanghai.aliyuncs.com/insi-tech/<框架>:<tag>
```

完整构建环境、物料与构建流程见 [AGENTS.md](AGENTS.md)。

## 验证

```bash
# GPU 冒烟（设备节点版；Mars 平台不用 --gpus）
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g <镜像> python -c "
import torch; assert torch.cuda.is_available()
x = torch.randn(256,256,device='cuda'); print(float((x@x).sum()))"
```

测试条件：Mars GPU 真机；各镜像专属门禁（导入探针 + 生成 e2e）与逐项验证数据见 [AGENTS.md](AGENTS.md) 及各镜像目录 AGENTS.md。

## 运行

```bash
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/model:/models/m -p <端口>:<端口> <镜像> <启动命令>
```

- Demo 案例：见各镜像目录 README（sglang：`launch_server` + `/generate`；vllm-omni：diffusion t2i；llamacpp：`llama-cli`/`llama-server`）
- 模型：Qwen3.5-4B（sglang/vllm 验证）、Qwen3.5-2B GGUF（llamacpp 验证）、MiniMax-H3-Image（omni diffusion 验证）
- sglang 部署 flags 见其 README（`--attention-backend triton --disable-cuda-graph --skip-server-warmup`）

## Release 情况

各镜像按 RC tag 发布。**`RC` 前缀为非官方镜像标识**：`RC` + 日时分（DDHHMM，如
`RC200022` = 12月20日 00:22 构建），带此标识的镜像由本仓库构建发布，区别于官方发布镜像。
完整镜像地址（可直接复制）+ 全部已发布 ACR 清单（digest/发布/日期；台账核对版）：

| 框架 | 版本 | ACR 镜像引用（registry.cn-shanghai.aliyuncs.com/insi-tech/） | digest | Tag/Release | 日期 | 状态 |
|------|------|------|--------|-------------|------|------|
| vLLM | 0.35 | `vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022` | sha256:6201b998… | — | 2026-12-20 | 已发布 |
| vLLM | 0.36 | `vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015` | sha256:8dbddecb… | 0.36.0（Release+wheel 附件） | 2026-12-27 | 已发布 |
| vLLM-Omni（多模态） | 0.35 | `vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027` | sha256:73d8965b… | — | 2026-12-20 | 已发布 |
| SGLang | 0.5.23（A3 配置） | `sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935` | sha256:95467ce4… | v0.5.23.1（Release+wheel） | 2026-12-29 | **已发布（当前）** |
| SGLang | 1.0.0（A3 配置） | `sglang-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC292102` | sha256:d224317e… | v1.0.0.1（Release+wheel） | 2026-12-30 | **已发布（当前）** |
| SGLang | 0.5.23（历史） | `sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC201437` | sha256:ce518687… | — | 2026-12-20 | 已发布（被 RC291935 取代） |
| SGLang-Omni（omni/语音/TTS 运行时） | 0.3.0（宿主 sglang 1.0.0） | `sglang-omni-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950` | sha256:39bedc23… | — | 2026-12-21 | 已发布 |
| llama.cpp | 1.2.0 | `llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015` | sha256:9726c8be… | — | 2026-12-20 | 已发布 |
| llama.cpp | 1.2.0 | `llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649` | sha256:27e2eb86… | — | 2026-12-22 | 已发布 |
| llama.cpp | 1.2.0（版本线归一） | `llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013` | sha256:9eca077c… | — | 2026-12-28 | **已发布（当前）** |

清单口径：digest 为台账记录短哈希（前 8 hex；两条 SGLang A3 全量 digest 可 `crane digest` 核验，见各版本 README）；Tag/Release「—」= 台账无对应代码仓 tag/Release 记录（不臆造，需要时向对应维护线查询）；llamacpp RC231607 **从未推 ACR**、已被 RC282013 取代，不计入（经 llamacpp 维护线核对）；ACR 内废弃 notorch-nopy 占位 tag 不计入。llamacpp 系已发布 = RC201015/RC221649/RC282013 三行（与 llamacpp-mars 台账及维护线记录核对一致）。各镜像版本详情：`sglang-mars/SGLANG-0523-README.md`、`sglang-mars/SGLANG-100-README.md` 等。

许可与引用：镜像基于各上游开源项目构建（许可见各镜像目录）；构建仓库的命名与发布约定见 [AGENTS.md](AGENTS.md)。

## Disclaimer / 免责声明

本仓库代码基于上游开源项目适配修改，仅供研究测试使用。运行产生的任何系统异常、GPU 硬件损坏、数据丢失等风险，均由使用者自行承担，仓库维护者不承担相关责任。使用即表示同意本声明。联系邮箱：labelnet@foxmail.com。

The code in this repository is adapted from upstream open-source projects for research and testing only. Users shall bear all risks including system exceptions, GPU hardware damage, data loss, etc. The maintainers are not liable for any damages. By using this code, you agree to this disclaimer. Contact: labelnet@foxmail.com.
