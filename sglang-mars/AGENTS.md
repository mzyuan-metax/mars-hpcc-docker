# AGENTS.md — sglang-mars 镜像构建细则

> 通用流程/物料/推送见根 `AGENTS.md`；底座层细节见 `../vllm-mars/AGENTS.md`。
> 本文件只记录 sglang 镜像特有事项。

## 1. 构建决策记录

- **独立底座（不基于 vllm-mars）**：sglang 1.0.0 线 pin transformers 5.19.0，
  与 vllm-mars 0.35 线的 5.25.1 互斥；且 sglang 镜像不需要 vllm/vllm_mars
  （~8GB 冗余）。骨架层（debs/conda/驱动/SDK/torch）与 vllm-mars Dockerfile
  逐字一致 → 同机 BuildKit 层复用（若未命中则多花 ~15min 重建 SDK 层，可接受）。
- **闭包 = 真机 sglang-venv 精确差集**：`requirements-sglang.txt`（142 pin）
  = sglang-venv `pip list --format=freeze` 去掉 torch/triton/pip/setuptools/wheel。
  venv 是 1.0.0 线真卡验证态（/generate + /v1/chat/completions 通过）。
  **不要手工增删 pin**；venv 重建后重新生成。
- **sglang-kernel wheel 来源**：从已验证 venv 的 dist-info 用 `wheel pack`
  重打包（`sglang_kernel-0.4.4+mars3.10.2.6.torch2.13.0-py3-none-any.whl`），
  与镜像内容逐字节一致。原始构建源 = 构建机 `~/sglang-mars-src/sgl-kernel`
  （纯 Python setuptools 打包；算子不在其中——sgl-kernel 是 API 层，编译算子
  来自 hcoplib 的 `torch.ops.sgl_kernel.*` 命名空间）。
- **版本线选择 1.0.0**：构建机存在 0.5.21/0.5.23/1.0.0 三条线的 wheel
  （`~/sglang-mars-dist-*/`），但**真机验证 venv（sglang-venv）装的是 1.0.0**
  （含生成验证）；0.5.x 线的转换报告在工作区（.sglang-mars-work/REPORT-*.md），
  其闭包（transformers 5.12.0 等）与 1.0.0 线不通用。发 0.5.x 线镜像时
  重新生成对应 requirements 并换 wheel。
- **工具链层必留**：sglang 重度使用 triton-mars（运行时 JIT 编译 host C 模块
  + kernel），与 vllm 同理需要 gcc（见 vllm-mars 踩坑 11）。
- **构建时验证不含 GPU**：`import torch` + metadata 版本检查（零 GPU 风险）；
  `import sglang`/算子探针/生成 e2e 一律放构建后带卡容器（README 门禁）。

## 2. 本镜像踩坑记录

1. **venv 污染检查**：生成 requirements 时须剔除与 sglang 无关的包
   （本次 sglang-venv 恰无 vllm/omni 残留；若未来 venv 混入他栈包，
   用 resolve 脚本的 found/missing 报告人工甄别）。
2. **apache-tvm-ffi 双版本**：sglang 依赖 `apache-tvm-ffi==0.1.11`（sglang
    METADATA），真机 venv 实装 `0.1.11+mars3.10.2.6`（mars 重构建版，wheel 在
    构建机 `~/tvm-ffi-wheels/`）。PEP 440 下 `==0.1.11` 匹配带本地版本候选，
    pip 解析无冲突；镜像按 venv 实装版本 pin（`0.1.11+mars3.10.2.6`）。
3. **xgrammar 版本**：1.0.0 线用 0.2.7（vllm-mars 0.35 线用 0.2.9）——
    跨线复制 wheel 会版本错位，务必按 requirements pin 收集。
4. **BuildKit 相对路径/离线 syntax 行**等通用坑同 vllm-mars（见其踩坑 1/2）。
5. **`wheel pack` 重打包 sglang-kernel 的目录名陷阱**：模块目录是 `sgl_kernel/`
   （短名），dist-info 是 `sglang_kernel-*.dist-info`（长名）——二者不同名！
   首次重打包只拷了 dist-info（`cp -r sglang_kernel` 静默失败被 `2>/dev/null`
   吞掉），产出的 wheel 只有元数据没有模块 → 镜像内 `import sgl_kernel` 报
   ModuleNotFoundError。修复：两个目录都拷（`sgl_kernel/` + `sglang_kernel-*.dist-info/`）
   再 pack；重打包后必须验证 wheel 内容（`zipfile.namelist()` 含 `sgl_kernel/__init__.py`）
   + 容器内 import。**教训：重打包后验证内容，不要信任工具静默成功。**
6. **torch.ops.sgl_kernel 命名空间不在纯 import 后出现**：`import hcoplib._C`
   后 `dir(torch.ops)` 无 sgl_kernel 命名空间（算子注册时机与 sglang 平台
   初始化相关）；无 GPU 探针只验到模块级（`import sgl_kernel`）+ 版本，
   算子在位性以 GPU e2e（/generate）为准。
7. **共享真机 GPU 争用**：机器有其他并行负载（hcoplib pytest / sgl_diffusion）
   时，`htkwCreateQueueBlock ioctl ... timeout, Retrying` 会反复出现（队列创建
   争用，非镜像问题——torch 对照同样出现但重试 succeed）。GPU 验证前先看
   `ht-smi` 进程表避开重负载时段；验证命令带超时 + 重试日志属正常。

## 3. 组件版本矩阵（sglang 1.0.0 线，2026-12-20）

| 组件 | 版本 | 备注 |
|------|------|------|
| ubuntu | 22.04 | 离线包（crane pull amd64） |
| HPCC SDK | 3.10.2.6 | 构建机 `/mnt/data1/pkgs/X201/hpcc-sdk-3.10.2.6` |
| Mars 驱动 | 3.100.2 | umd |
| torch | 2.13.0+mars3.10.2.6 | cp312 |
| triton | 3.6.0+mars3.10.2.6torch2.13 | cp312 |
| sglang | 1.0.0+mars3.10.2.6 | py3-none-any（纯 Python） |
| sglang-kernel | 0.4.4+mars3.10.2.6.torch2.13.0 | py3-none-any（API 层；venv 重打包） |
| hcoplib | 0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13 | 算子底座（sgl_kernel 命名空间） |
| flashinfer | 0.2.6+mars3.10.2.6torch2.13 | try/except 守护 |
| transformers | 5.19.0 | 1.0.0 线 pin（与 vllm-mars 0.35 线 5.25.1 互斥） |
| xgrammar | 0.2.7 | — |
| torchao | 0.9.0 | — |
| numpy | 1.26.4 | 覆盖 conda 自带版本（venv 实证） |
| 闭包 | 142 pin | requirements-sglang.txt（sglang-venv 差集） |

## 4. 发布记录

| 日期 | tag | 构建结果 | 验证 | 推送 |
|------|-----|----------|------|------|
| 2026-12-20 | `...RC200958`（作废） | ⚠️ sgl_kernel wheel 重打包缺模块目录（踩坑 5） | 构建时验证过但 `import sgl_kernel` 失败 | 未推送，镜像已删 |
| 2026-12-20 | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC201019` | ✅ 构建成功（31.3GB 磁盘/10.8GB 内容；修正版 sgl_kernel wheel） | ✅ 无 GPU 探针（import sglang/sgl_kernel + 版本全对 + hcoplib 加载）；GPU e2e 待跑 | 待推送 |
