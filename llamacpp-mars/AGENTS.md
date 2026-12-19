# AGENTS.md — llamacpp-mars 镜像（占位）

> 镜像尚未构建。本文件在启动 llamacpp-mars 镜像工作时填充，结构参照
> `../vllm-mars/AGENTS.md`（构建决策 / 踩坑记录 / 组件版本矩阵 / 发布记录）。

## 启动前必读

- 命名规则与 tag 格式：根 `README.md`（**tag 禁 `+`**、RC 日时分必带；
  llama.cpp 无 pip 版本概念，框架版本字段用 git describe/tag，如
  `b6020` 或 `v0.9.x`，含 SDK 版本段）；
- 构建环境/物料/推送流程：根 `AGENTS.md`；
- llama.cpp-mars 移植知识：技能 `mars-hpcc-llamacpp` + 仓库
  mzyuan-metax/llama.cpp-mars（双宏 vendor shim、htcc/cu-bridge 双构建路径、
  HF→GGUF 转换与 Q4_K_M 量化管线、test-backend-ops 门禁）。

## 决策待定项

1. 镜像形态：纯运行镜像（预编译二进制 + SDK 运行库子集）vs 含工具链；
2. llama.cpp 版本锚点（上游 tag + mars 分支 sha 的 tag 字段写法）；
3. 模型分发：镜像内不带模型，挂载约定写入 README；
4. 是否需要 VPU/FFmpeg 扩展形态（独立评估）。