# llamacpp-mars 镜像（规划中）

Mars HTHPCC GPU（X201）上的 llama.cpp 推理镜像（GGUF 模型，单卡/多卡）。

## 状态

**规划中，尚未构建。** 本目录为占位：Dockerfile/build.sh/物料清单待
llama.cpp-mars 构建产物（二进制或 wheel）就绪后补充。

## 规划要点

- 源码：llama.cpp-mars（GGML_USE_HIP + GGML_USE_HPCC 双宏 vendor shim 方案，
  仓库 mzyuan-metax/llama.cpp-mars；手工 htcc 与 cu-bridge CMake 双构建路径）；
- 形态候选：
  a) **运行镜像**：底座 ubuntu:22.04 + Mars 驱动(umd) + SDK 运行库（htsml/
     hcruntime 等，无需 llvm 全量）+ 预编译 llama.cpp 二进制 + 模型挂载约定；
  b) 与 VPU/FFmpeg 集成的扩展形态（htVpue/h264_htenc 视频编解码）另行评估；
- 体积目标：运行镜像远小于 vllm-mars（无 torch/SDK 编译器，预计 <5GB）；
- 验证门禁（拟）：llama-cli 推理（Qwen GGUF 量化模型）+ llama-bench +
  test-backend-ops 抽样；
- 已知平台坑（移植期实证）：wcuda*/libruntime_cu 链接、GGML_ALL_WARNINGS
  探测、HPCC_PATH 门控 torch inductor。

## 待办

1. [ ] 确定镜像形态（运行镜像 vs 含构建工具链）与 llama.cpp 版本 tag；
2. [ ] 真机产出预编译二进制（或随镜像内 CMake 构建的口径决策）；
3. [ ] 编写 Dockerfile（底座 + 驱动 umd + SDK 运行库子集）；
4. [ ] 真卡验证 + 按根 README 命名规则发布。