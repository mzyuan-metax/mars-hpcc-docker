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
- **A3 配置镜像（老板决策，2026-12-29）**：镜像内容 = A3 优化配置——sglang wheel
  从 origin/0.5.23 重建（PR #9-#24 全并：QSA/GDN/JIT/smem 修复链 + HC dynamic +
  conv1d native 路由 + **启动自动 prefill_shapes warmup 默认启用**，零 flag 开箱
  即用）；flashinfer wheel = 12-20 基座 + c395fff1（gdn 状态契约对齐）单文件注入
  （jit/core.py 67f2b8d2 未注入 = 战役验证口径；全 wheel 重建 = follow-up）。
  稳态验证（3 次×max）= 0523 117/145/143-145 tok/s（256²/1K²/3K1K，对基准
  1.15-1.16x）；首请求 TTFT 154-328ms 温级（冷启动 4933ms → 13-16x 改善）。
  1.0.0 镜像排 0.5.23 之后（其 flashinfer 依赖面 58 模块/197 处 = 上次作废原因，
  先评估 compat 面再定排期）。新 wheel 物料位 = ~/mars-hpcc-docker-materials/
  sglang-wheels/（build.sh rsync 源；旧 wheel 备份 .pre-a3mat）。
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
  - `SGLANG_GDN_CHUNK_H_NUM_STAGES=1`（ENV）：GDN 线性注意力内核 shared
    memory 适配（见踩坑 9）；
  - `HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3`（ENV）：共享/繁忙 GPU 上 htcc 探测
    GPU 会挂起，封顶之（离线构建技能的标准共享机设置）；
  - `--attention-backend triton`（部署参数）：flashinfer attention backend
    需要新 API；mars 正确路径 = triton-mars kernel（0.5.14 验证线同款）；
  - `--disable-cuda-graph`（部署参数）：mars 不支持 graph capture；
  - `--skip-server-warmup`（部署参数）：跳过启动预热 dummy 请求（繁忙共享
    宿主机上预热阶段观察到 ringbuf 创建抖动；首个真实请求承担 JIT 编译）。
  以上三 flag 组合于 2026-12-20 真卡 e2e 验证（/generate + /v1/chat/completions）。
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
   结论与处置：`ht-smi -r -y -i <gpu>` warm reset（用户授权，双卡空闲时执行）
   + 下述踩坑 9/10 修复 + `--skip-server-warmup` 后，生成 e2e 通过（/generate
   + /v1/chat/completions）。ringbuf 超时对负载/进程残留敏感——验证前确认
   GPU 空闲、勿中途强杀 GPU 进程；镜像内容本身无错（导入/模型加载/KV 全验证过）。
8. **compat 生成器的两个实现坑**（已修，留档）：
   - `.py`→包转换必须重写被转模块的相对导入（`.xxx`→`..xxx`）——否则
     模块自身的 `from .api_logging import ...` 在转换后指向错误位置；
   - 顶层符号收集的正则必须允许缩进（`^\s*from flashinfer import`）——
     sglang 的急切导入多在 `if:`/`try:` 块内（带缩进），`^from` 会漏掉
     （首版漏掉 flashinfer_backend.py 的导入 → fast_decode_plan 仍缺失）。
   - flashinfer/__init__.py 追加块有 marker，重跑生成器前先 force-reinstall
     flashinfer 恢复原始文件（pip uninstall 只删 RECORD 内文件，stub 文件
     会存活——顶层符号块则必须重置 __init__.py）。
9. **GDN 线性注意力内核 shared memory 超限（Qwen3.5/3.8 hybrid SSM 必备修复）**：
   Qwen3.5/3.8 是 hybrid SSM 模型，GDN（gated delta net）路径调用 sglang 自带
   triton FLA 内核 `chunk_gated_delta_rule_fwd_kernel_h_blockdim64`——默认
   `num_stages=2` 需 **69632B shared memory，超 Mars GPU 硬限 65536B**
   （`shared_memory_per_block_optin` 也是 65536，无 opt-in 余量）→
   `triton.runtime.errors.OutOfResources`，调度器崩溃。修复：ENV
   `SGLANG_GDN_CHUNK_H_NUM_STAGES=1`（流水线缓冲减半 ~38KB，功能正常、
   GDN 性能略降）。该内核配置有 env 旋钮（`SGLANG_GDN_CHUNK_H_BV/NUM_WARPS/
   NUM_STAGES`，chunk_delta_h.py）。**vllm-mars 无此问题**（其 Qwen3.5 GDN 走
   hcoplib 原生算子，非 triton FLA）；fla 0.5.0 移植线（flash-linear-attention-mars）
   的纯 Triton 路径曾在 Mars GPU 验证过——sglang 自带副本的该 variant 配置未对齐
   Mars GPU smem 限制。
10. **sglang-kernel JIT 需 cu-bridge nvcc shim**：sglang-kernel 的部分算子
    （`sgl_kernel_jit_*`，如 clamp_position）运行时经 `<CUDA_HOME>/bin/nvcc`
    JIT 编译（toolchain.py `device_compiler_path()` 对 mars 无特例，恒返回
    nvcc）。mars 无 NVIDIA nvcc → 镜像内放 `cu-bridge-nvcc.sh` shim 到
    `/usr/local/cuda/bin/nvcc`（设 HPCC_PATH/CUCC_PATH/HPCC_CLANG_PATH/CUDA_PATH
    后 `exec cucc "$@"`；cucc 随 SDK 装在 `/opt/hpcc/tools/cu-bridge/bin/`，
    nvcc-flag 兼容、目标 htcc）。与离线构建的 fa-cudir/vllm-build cuda-toolkit
    nvcc 同模式。**无 shim 时首个触发 JIT 的请求会 `Failed to build JIT module`
    崩溃调度器**。
11. **KV-Cache JIT 内核构建失败（优雅回退，待查）**：`sgl_kernel_jit_kvcache_
    2048_2048_128_false` 构建失败（shim 在位时仍失败，原因待查）→ sglang
    回退非 JIT KV-cache 路径，**生成正常**（e2e 验证）。不阻塞发布；后续可查
    其构建错误（JIT cache 目录 `/root/.cache/sglang/jit/sm80/`）。

## 3. 组件版本矩阵（sglang 0.5.23 线，2026-12-20；A3 重建 2026-12-29）

| 组件 | 版本 | 备注 |
|------|------|------|
| ubuntu | 22.04 | 离线包（crane pull amd64） |
| HPCC SDK | 3.10.2.6 | 构建机物料目录（build.sh 自动探测 `hpcc-sdk-3.10.2.6`；型号子目录名不硬编码） |
| Mars 驱动 | 3.100.2 | umd |
| torch | 2.13.0+mars3.10.2.6 | cp312 |
| triton | 3.6.0+mars3.10.2.6torch2.13 | cp312 |
| sglang | 0.5.23+mars3.10.2.6 | py3-none-any（纯 Python；A3 重建 2026-12-29 = origin/0.5.23 @ PR #9-#24） |
| sglang-kernel | 0.4.4+mars3.10.2.6.torch2.13.0 | py3-none-any（API 层；venv 重打包） |
| hcoplib | 0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13 | 算子底座（sgl_kernel 命名空间） |
| flashinfer | 0.2.6+mars3.10.2.6torch2.13 | try/except 守护；A3 = 12-20 基座 + gdn 状态契约注入（c395fff1） |
| transformers | 5.19.0 | 0.5.23 线 pin（与 vllm-mars 0.35 线 5.25.1 互斥） |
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
| 2026-12-20 | `0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC201437` | ✅ 构建成功（RC201241 + cu-bridge nvcc shim + GDN stages=1 ENV） | ✅ 构建时验证 + 容器探针 + **生成 e2e 通过**：Qwen3.5-4B 真卡，/generate 连贯结构化答案（finish=length@64tok，1.6s）+ /v1/chat/completions（enable_thinking:false）"2"（finish=stop，2tok）；KV-Cache JIT 优雅回退（踩坑 11，不影响生成） | ✅ **已发布 ACR**（digest sha256:ce518687...，2026-12-20 17:00） |
| 2026-12-29 | `...RC291859` / `...RC291915`（作废） | ⚠️ A3 配置构建两轮——RC291859：镜像缺 flash_mla 包（守护补丁从未进分支，#25 修复）；RC291915：pip 闭包缺 tilelang → QSA decode einsum 回退（itl 2.35x，③ 门 ratio 0.43 停报——老板 gate 拦截生效） | 非性能项两轮均过（冒烟/导入/auto-warmup 实证） | 未推送，本地已删 |
| 2026-12-29 | `0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935` | ✅ 构建成功（A3 配置 = sglang wheel @ origin/0.5.23 4a2be6636b（PR #9-#25 全栈）+ flashinfer gdn 契约注入 + pip 闭包 tilelang 修复：+tilelang/ml-dtypes/z3-solver/flash-linear-attention、numpy 2.5.5） | ✅ 验证门禁（GPU 冒烟+导入探针）+ **③ 基准门 PASS：镜像 C1 = 117.74/145.15/144.44 vs 当日 A3 = ratio 1.00-1.01** + ⑥ 镜像级测试 C1/2/3/4/8×3 尺寸 = 15 点 CSV（imgtest-matrix-0523.csv）+ 生成探针连贯 + 镜像内 auto-warmup 实证（TTFT 温级） | ✅ **ACR 已推**（digest sha256:95467ce4...）+ sglang-mars **v0.5.23.1** tag/Release（wheel 附件）+ Gitee（branch+tag 同步） |
| 2026-12-29 | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC292043`（作废） | ⚠️ 1.0.0 线首建——serve 面全过（server+graph capture+auto-warmup 18/18+/v1/chat/completions 200 OK）但 9/9 bench rc=1：1.0.0 分支缺 mmmu datasets 守护（benchmark.datasets.__init__ 无条件 import mmmu → 镜像无 datasets 包 → bench CLI import 即崩；host venv 靠运行期守护补丁能跑、分支没有——#25 守护只移植了 0523 漏 1.0.0） | 停报项均过；bench 面全崩（import 级） | 未推送 |
| 2026-12-30 | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC292102` | ✅ 构建成功（1.0.0 线 = sglang wheel @ origin/1.0.0 340f8dbf65（#22/#24/#26 全栈，#26=mmmu datasets 守护）+ flashinfer gdn 契约注入 + pip 闭包 tilelang 修复同 0523） | ✅ 验证门禁 + **③ 基准门 PASS：镜像 C1 vs 当日 A3-1.0.0（114.35/135.52/143.64）= worst ratio 0.99** + ⑥ 镜像级测试 C1/2/3/4/8×3 尺寸 = 15 点 CSV（imgtest-matrix-1.0.0.csv）+ 生成探针连贯 + 镜像内 auto-warmup 实证 | ✅ **ACR 已推**（digest sha256:d224317e...）+ sglang-mars **v1.0.0.1** tag/Release（wheel 附件）+ Gitee（branch+tag 同步） |

## 5. A3 参考配置（2026-12-29，Qwen4-35B-A3B tp=2 实证）

0523 线启动（容器内；权重挂载 + 设备节点；镜像 ENV 已预置）：

```bash
python -m sglang.launch_server --model-path /models/m --port 30000 --trust-remote-code \
  --tp 2 --attention-backend triton --disable-prefill-cuda-graph \
  --cuda-graph-max-bs-decode 2 --mem-fraction-static 0.733 \
  --linear-attn-prefill-backend triton --linear-attn-decode-backend triton \
  --linear-attn-verify-backend triton --mamba-ssm-dtype bfloat16 \
  --speculative-algorithm NEXTN --speculative-num-steps 3 \
  --speculative-eagle-topk 1 --speculative-num-draft-tokens 4 \
  --disable-fast-image-processor \
  --json-model-override-args '{"text_config":{"ple_offload_embedding":true,"ple_offload_backend":"pinned"}}'
```

1.0.0 线：`--disable-fast-image-processor --json-model-override-args ...` 替换为
`--image-processor-backend pil`（Qwen4 原生解析，无需 PLE override）。

- **启动自动预热**：prefill_shapes 默认启用（64..32K 18 形状，无需 flag）——首请求
  温级（154-328ms）；共享/繁忙机 `--skip-server-warmup` 仍可用（代价：首真实请求
  承担 JIT）。
- 镜像 ENV 已预置：SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1 / HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3 /
  SGLANG_GDN_CHUNK_H_NUM_STAGES=1 / HF_HUB_OFFLINE=1 / TRANSFORMERS_OFFLINE=1 / LD_LIBRARY_PATH。
- A3 口径显式选 triton linear-attn 后端、不依赖 flashinfer 可用性；1.0.0 host venv
  验证时含 SGLANG_IS_FLASHINFER_AVAILABLE=false（host 口径），镜像内不预置（A2 不依赖；
  fi 路径按需自设）。
- 稳态基线（C=1，3 次×max，graph decode ON + MTP）：0523 = 117.04/144.72/143.47、
  1.0.0 = 114.35/135.52/143.64 tok/s（256²/1K²/3K1K）；数据 = mars-hpcc-data c216777。
