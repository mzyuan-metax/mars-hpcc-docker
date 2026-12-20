# AGENTS.md — sglang-mars 镜像构建细则

> 通用流程/物料/推送见根 `AGENTS.md`；底座层细节见 `../vllm-mars/AGENTS.md`。
> 本文件只记录 sglang 镜像特有事项。

## 1. 构建决策记录

- **独立底座（不基于 vllm-mars）**：sglang 线 pin transformers 5.19.0，
  与 vllm-mars 0.35 线的 5.25.1 互斥；且 sglang 镜像不需要 vllm/vllm_mars
  （~8GB 冗余）。骨架层（debs/conda/驱动/SDK/torch）与 vllm-mars Dockerfile
  逐字一致 → 同机 BuildKit 层复用（若未命中则多花 ~15min 重建 SDK 层，可接受）。
- **版本线选择 0.5.23（用户决策，2026-12-20）**：1.0.0 线 wheel 虽已构建，
  但其 flashinfer 依赖面（58 模块/197 处新 API 引用）与 mars flashinfer 0.2.6
  差距过大；0.5.23 线（wheel 已构建于 `~/sglang-mars-dist-0523/`）经用户确认
  作为发布线。0.5.21/0.5.23/1.0.0 三线 wheel 都在构建机，换线 = 换 wheel +
  重生成 requirements。
- **闭包**：`requirements-sglang.txt`（142 pin，源自 sglang-venv 差集，
  0.5.23 线沿用同一闭包——sglang 版本 pin 换为 0.5.23，其余依赖经
  真机模型加载+KV 分配验证可用）。sglang-kernel 0.4.4（纯 Python API 层，
  算子来自 hcoplib `torch.ops.sgl_kernel.*`；上游要求 ≥0.4.9 的版本门禁
  用官方逃生口跳过，见下）。
- **flashinfer mars 兼容层（关键设计）**：sglang 0.5.x 急切引用比 mars
  flashinfer 0.2.6 更新的 API（52+ 子模块 + 28+ 顶层符号：fused_moe.core、
  moe_ep、autotuner、comm.mnnvl、cute_dsl.*、fp4_quantization、
  fast_decode_plan...）。`tools/make_flashinfer_mars_compat.py` 在**镜像构建
  时**运行：扫描 sglang 全部 flashinfer 引用 → 为缺失子模块生成 stub 文件
  （.py 模块需转包时自动转换并重写其相对导入）→ 为缺失顶层符号在
  flashinfer/__init__.py 追加 stub。stub = 元类对象：可继承/可调用/可作
  装饰器，真实使用抛 NotImplementedError（mars 栈本就不支持这些特性）。
  幂等（marker 检查）。**重打包/重生成后必须验证内容**（见踩坑 5/8）。
- **运行 flags（镜像 ENV + 部署命令）**：
  - `SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1`（ENV）：上游要求
    flashinfer≥0.7.2 / sglang-kernel≥0.4.9，mars 栈为 0.2.6/0.4.4——官方
    逃生口跳过版本门禁（移植版已守护全部厂商路径）；
  - `--attention-backend triton`（部署参数）：flashinfer attention backend
    需要新 API；mars 正确路径 = triton-mars kernel（0.5.14 验证线同款）；
  - `--disable-cuda-graph`（部署参数）：mars 不支持 graph capture；
  - `HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3`（ENV）：共享/繁忙 GPU 上 htcc 探测
    GPU 会挂起，封顶之（离线构建技能的标准共享机设置）。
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
7. **htkw ringbuf 创建超时（-110）——驱动层问题，生成 e2e 的头号阻塞**：
   `htkwCreateQueueBlock ioctl create queue block timeout`（用户态）对应内核
   `HTCD ... create ringbuf failed, -110 (ETIMEDOUT)`（dmesg，UMD 无限重试）。
   实测规律：
   - **模型加载 + KV cache 分配始终成功**（run7/8/9/11/12 均到达 KV 分配，
     662k tokens）——已有上下文的 ringbuf/内存操作正常；
   - **triton JIT warmup 阶段的 ringbuf 创建必超时**（所有带卡运行，双卡、
     空闲/繁忙均现）——sglang 启动必经此阶段 → 生成 e2e 无法完成；
   - 简单 `torch.cuda.Stream()` 在 GPU 空闲时可成功、在并行负载
     （sgl_diffusion/hcoplib pytest）运行时超时——队列创建对负载敏感；
   - **强杀 GPU 进程会留下残留状态**，加剧后续 ringbuf 创建失败
     （见 llamacpp AGENTS 同款教训）；验证脚本务必自然超时/正常退出。
   结论：超出用户态可修范围，需驱动复位/重启机器（用户决策）；镜像内容
   本身无错（导入/模型加载/KV 全验证过）。
8. **compat 生成器的两个实现坑**（已修，留档）：
   - `.py`→包转换必须重写被转模块的相对导入（`.xxx`→`..xxx`）——否则
     模块自身的 `from .api_logging import ...` 在转换后指向错误位置；
   - 顶层符号收集的正则必须允许缩进（`^\s*from flashinfer import`）——
     sglang 的急切导入多在 `if:`/`try:` 块内（带缩进），`^from` 会漏掉
     （首版漏掉 flashinfer_backend.py 的导入 → fast_decode_plan 仍缺失）。
   - flashinfer/__init__.py 追加块有 marker，重跑生成器前先 force-reinstall
     flashinfer 恢复原始文件（pip uninstall 只删 RECORD 内文件，stub 文件
     会存活——顶层符号块则必须重置 __init__.py）。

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
| 2026-12-20 | `1.0.mars3.10.2.6-...-RC201019`（作废） | 1.0.0 线（用户改选 0.5.23） | 1.0.0 flashinfer 依赖面过大（58 模块/197 处） | 未推送，镜像已删 |
| 2026-12-20 | `0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC201241` | ✅ 构建成功（0.5.23 线 + flashinfer 兼容层 39 模块 stub + 28 顶层符号 stub + ENV flags） | ✅ 构建时验证（import torch/sglang/版本）；✅ 容器探针（STUBS_AND_BACKEND_OK：顶层 stub + flashinfer_backend 可导入）；✅ 真卡模型加载+KV 分配（run7/8/9/11/12，Qwen3.5-4B，662k tokens）；⚠️ 生成 e2e 被驱动层 ringbuf -110 阻塞（踩坑 7，待驱动复位/重启后补跑） | 待推送（e2e 门禁待补） |
