# sglang-mars 镜像（规划中）

Mars HTHPCC GPU（X201）上的 SGLang 推理镜像。

## 状态

**规划中，尚未构建。** 本目录为占位：Dockerfile/build.sh/物料清单待 sglang-mars
源码线稳定后补充。

## 规划要点

- 源码：sglang-mars（sglang 0.5.x Mars 移植线，仓库 mzyuan-metax/sglang-mars）；
- 底座：与 vllm-mars 同构——ubuntu:22.04 + conda py3.12 + Mars 驱动(umd) +
  HPCC SDK 3.10.2.6 + pytorch-mars 2.13/triton-mars 3.6（复用 vllm-mars 镜像
  作基础镜像亦可，取决于是否要剥离 vllm 栈）；
- 算子：sgl_kernel 已并入 **hcoplib**（`hcoplib._C`/`sgl_kernel` 模块），无需
  单独编译 sgl-kernel；
- 依赖闭包：sglang 运行依赖（pillow/fastapi/zmq 等）以真机验证过的 venv 差集
  生成 requirements（方法同 vllm-omni-mars 的 `tools/gen_requirements_omni.py`）；
- 已知平台坑（sglang-mars 移植期实证，镜像内同样适用）：JIT 内核的
  `=f/=h` asm 约束、`%%laneid` PTX、libdevice `__nv_*` 符号需 `__HPCC__` 回退；
  Triton tile/num_stages 受 64KB smem/块限制；
- 验证门禁（拟）：`/generate` 与 `/v1/chat/completions` 真卡对拍 + 生成 e2e。

## 待办

1. [ ] 确定 sglang 版本线（0.5.14 / 1.0.0）与配套 hcoplib/torch 版本；
2. [ ] 真机构建 sglang wheel + 闭包收集；
3. [ ] 编写 Dockerfile（基础镜像策略：复用 vllm-mars vs 裸底座）；
4. [ ] 真卡验证 + 按根 README 命名规则发布。