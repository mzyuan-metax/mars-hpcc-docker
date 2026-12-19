# AGENTS.md — sglang-mars 镜像（占位）

> 镜像尚未构建。本文件在启动 sglang-mars 镜像工作时填充，结构参照
> `../vllm-mars/AGENTS.md`（构建决策 / 踩坑记录 / 组件版本矩阵 / 发布记录）。

## 启动前必读

- 命名规则与 tag 格式：根 `README.md`（**tag 禁 `+`**、RC 日时分必带）；
- 构建环境/物料/推送流程：根 `AGENTS.md`；
- 可复用资产：vllm-mars 的 Dockerfile 分层（驱动 umd / SDK / conda / torch /
  闭包五段式）与 `tools/fetch_jammy_debs.py`（离线 deb）；
- sglang-mars 源码与移植知识：技能 `mars-hpcc-sglang` + 仓库
  mzyuan-metax/sglang-mars（sgl_kernel 已并入 hcoplib）。

## 决策待定项

1. 基础镜像策略：
   a) 复用 vllm-mars 镜像（快，但带 vllm 栈冗余 ~8GB）；
   b) 裸底座重建（干净，复用 vllm-mars 的 debs/conda/驱动/SDK 层逻辑）。
   倾向 b（与 vllm-mars/vllm-omni-mars 并列的独立产品线），发布前确认。
2. sglang 版本线与配套组件版本（hcoplib/torch/triton/transformers）。
3. 是否需要 flashinfer/sa 等可选加速轮子入镜像。