# AGENTS.md — llamacpp-mars 镜像构建细则

> 通用流程/物料/推送见根 `AGENTS.md`。llama.cpp-mars 源码/移植/构建方法论见
> 技能 `mars-hpcc-llamacpp` + 仓库 mzyuan-metax/llama.cpp-mars。本文件只记录
> 镜像侧事项。

## 1. 构建决策记录

- **精简底座（无 python/torch/编译器层）**：llama.cpp 是原生 C++ 栈——镜像
  = ubuntu22.04 + 系统工具 deb + 驱动 umd + SDK 运行库 + 预编译二进制
  （~13GB，主体是 SDK）。不含 conda/torch/vllm（与 vllm-mars/sglang-mars
  产品线互不依赖）。
- **二进制来源 = 构建机 CMake 产物**：`~/llama-mars/build-cmake/bin/`
  （`mars/build_cmake.sh` 路径：TKIT + nvcc shim（cu-bridge）+ CMake/Ninja，
  GGML_USE_HIP+GGML_USE_HPCC 双宏）。build.sh 将该目录整体暂存进上下文
  （`llama-bin/`，gitignored）。二进制含 llama-cli/server/bench/quantize/
  test-backend-ops + libggml*.so + libllama-*-impl.so（~235MB）。
- **RPATH 兼容软链**：二进制 RPATH=/opt/hpcc-3.10.2/lib（构建机 SDK 布局，
  `/opt/hpcc` 是指向它的软链）；镜像内安装前缀是 /opt/hpcc → Dockerfile 补
  `ln -s /opt/hpcc /opt/hpcc-3.10.2`（已存在则跳过）。自带库（libggml* 等）
  经 ENV LD_LIBRARY_PATH=/opt/llama 解析（RPATH 中不存在的构建机绝对路径
  会被 loader 跳过，落到 LD_LIBRARY_PATH）。
- **SDK 全量安装（`-f`）**：llama 运行期不需要编译器，但 hthpcc-sdk-install
  的模块划分（llvm/umd/tools）与库归属未逐库验证，全量安装零风险（多出的
  htgpu_llvm ~数 GB 是体积代价）。**优化方向**（未验证，改前必须过门禁）：
  试 `-i umd,tools` 或按 ldd 反推最小 deb 子集直接 dpkg -i，可省 ~8-10GB。
- **debs 单一事实来源**：复用 `../vllm-mars/debs/`（build.sh 暂存副本，
  gitignored）；llama 镜像不用 debs-toolchain（无 JIT）。
- **tag 字段**：原生栈无 python/torch 依赖，tag 直接省略这两个字段
  （首版 RC201015 曾用 `notorch-nopy` 占位，2026-12-20 按用户要求废弃，
  真机镜像已重打为 `1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015`）；框架版本
  = 上游版本 + SDK（`1.2.0.hpcc3.10.2.6`）。仓库 commit 锚点记入下方台账。

## 2. 本镜像踩坑记录

1. **llama-server -m 必须指向具体 .gguf 文件**：目录不被扫描（仅分片
   `model-XXXXX-of-YYYYY.gguf` 例外），传目录报 "failed to load model"。
2. **thinking 模型输出位置**：Qwen3.5/Qwen4 默认落 `reasoning_content`，
   `content` 为空；要直接答案带 `"chat_template_kwargs": {"enable_thinking": false}`。
3. **杀远端 llama-server 勿用 `pkill -f "llama-server.*<port>"`**：会匹配 ssh
   自身命令行把会话杀掉（exit 255）；用 `ss -ltnp` 找 pid 再 kill。
4. **test-backend-ops 日志拼接**：多次运行日志拼接时核对单次数字（基线
   28015/28015）。
5. 构建机 ssh 系统配置损坏 → 所有 ssh/scp/rsync 加 `-F /dev/null`（同根手册）。

## 3. 组件版本矩阵（2026-12-20）

| 组件 | 版本 | 备注 |
|------|------|------|
| ubuntu | 22.04 | 离线包（crane pull amd64） |
| HPCC SDK | 3.10.2.6 | 全量安装（运行库 + 兼容软链） |
| Mars 驱动 | 3.100.2 | umd |
| llama.cpp | 1.2.0（上游 tag v1.2.0，仓库 commit 7b923e60） | GGML_USE_HIP+GGML_USE_HPCC shim（9 文件/309 行） |
| 量化基线 | Qwen4-35B-A3B Q4_K_M | pp512 1472.84 t/s / tg128 30.54 t/s（2026-12-19） |

## 4. 发布记录

| 日期 | tag | 构建结果 | 验证 | 推送 |
|------|-----|----------|------|------|
| 2026-12-20 | `...RC200958`（作废） | ⚠️ 缺 test-backend-ops（在仓库根不在 build-cmake/bin） | — | 未推送，镜像已删 |
| 2026-12-20 | `1.2.0.hpcc3.10.2.6-notorch-nopy-ubuntu22.04-amd64-RC201015`（首版 tag；后废弃占位符，真机已重打 `1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015`） | ✅ 构建成功（19.2GB 磁盘/6.67GB 内容；含 test-backend-ops） | ✅ 见 §5 | ✅ **已发布 ACR**（digest sha256:9726c8be...，2026-12-20 11:20；ACR 旧 tag 待后续推送时更新） |

## 5. 镜像验证记录（2026-12-20）

- 构建时 sanity：`llama-cli --version` → `version: 1.2.0 (build 0, commit unknown)` ✓
- test-backend-ops -b HPCC0 -b CPU：**2/2 backends passed，28017 ops OK**（TBO_EXIT=0）
- Qwen3.5-2B-Q4_K_M 容器内推理（-ngl 99，单卡）：**INFER_EXIT=0**，
  Prompt 340.1 t/s / Generation 82.3 t/s
- 共享真机注意：其他并行负载在跑时 htkw 队列创建会超时重试（机器争用，
  非镜像问题）；验证前 `ht-smi` 看进程表。
- **GPU 进程勿中途 kill**：timeout/强杀 GPU 进程会留下队列/上下文残留状态，
   subsequent 该卡上的队列创建（含简单 torch.cuda.Stream()）会 htkw 超时忙重试；
  kill 掉卡住的进程后可恢复。验证脚本用自然超时/正常退出。
