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
| 2026-12-20 | `1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015`（干净 tag；首版 notorch-nopy 占位 tag 已废弃） | ✅ 构建成功（19.2GB 磁盘/6.67GB 内容；含 test-backend-ops） | ✅ 见 §5 | ✅ **已发布 ACR**（干净 tag，digest sha256:9726c8be...，2026-12-20 17:08；旧 notorch-nopy tag 同镜像仍在 ACR，可经控制台删除） |
| 2026-12-22 | `1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649` | ✅ 构建成功（**新二进制树** `~/llama.cpp-mars/build-cmake`：VMM 内存池 + 多卡 NCCL→HCCL + CUDA graphs 默认开；libatomic1 deb 修复；**不含 test-backend-ops**（按用户要求）） | ✅ 见 §6 | ✅ **已发布 ACR**（digest sha256:27e2eb86...，2026-12-22 17:29） |
| 2026-12-23 | `1.2.0.1.hpcc3.10.2.6-ubuntu22.04-amd64-RC231607` | ✅ 构建成功（**v1.2.0.1/b13494 性能最优线**：NCCL→HCCL 保留 + VMM 编译排除；**新打包规范合规**：WORKDIR /workspace + debs-toolchain 可编译环境 + 无 tbo） | ✅ 见 §7 | ⚠️ 被 RC282013 取代（版本线归一后 1.2.0.1 前缀废弃；镜像内容与 RC282013 相同，不再同步） |
| 2026-12-28 | `1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013` | ✅ 构建成功（**版本线归一后首个镜像**：llama.cpp-mars v1.2.0 线/引擎 b13494，内容与 RC231607 相同——同一二进制树 `~/llama-mars-v1201/build-cmake`，tag 前缀 1.2.0.1→1.2.0 对齐归一版本线；NCCL→HCCL 保留 + VMM 编译排除；打包规范合规：WORKDIR /workspace + debs-toolchain + 无 tbo） | ✅ 见 §8 | ✅ **已发布 ACR**（digest sha256:9eca077c...，2026-12-28 21:04；crane ls 核验 tag 在位） |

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

## 6. 镜像验证记录（2026-12-22，RC221649）

- **二进制来源切换**：`~/llama.cpp-mars/build-cmake`（新树，含 VMM + 多卡）；
  `libggml-cuda.so.1.3.0` md5 `7b8b2a6a...`（NEEDED `libhccl.so` + 8 个 `wcuMem`
  符号，与源码树逐字节一致）。build.sh 经 `LLAMA_BIN_DIR`/`LLAMA_REPO_DIR`
  环境变量指向新树（脚本默认值仍 `~/llama-mars`，未改——新树为当前事实源）。
- **libatomic 修复**：新构建（VMM/多卡原子代码）**传递依赖 `libatomic.so.1`**
  （llama-cli → libggml-cuda），而 llama 镜像无工具链层 → 构建 sanity
  `llama-cli --version` 失败。修复：新增 `libatomic1_12.3.0-1ubuntu1~22.04.5_amd64.deb`
  入 `vllm-mars/debs/`（git 入库，全镜像共享；版本与构建机已装一致）。
- **test-backend-ops 移除**：按用户要求不编/不带 tbo（新树 build_cmake.sh
  `LLAMA_BUILD_TESTS=OFF` 本就不产出）；验证门禁改为**仅推理 e2e**。
- 构建时 sanity：`llama-cli --version` → `1.2.0-dev` ✓（libatomic 修复后）。
- **推理 e2e**（Qwen3.5-2B-Q4_K_M，`-ngl 99` 单卡 GPU0，llama-server，
  `--device /dev/htcd --device /dev/dri/renderD128`）：`/health` 200 +
  `/v1/chat/completions`（enable_thinking:false）连贯中文回答（finish=stop，
  48 tok）；首请求 prompt eval 2.49 ms/tok（~402 t/s）/ generation 11.37 ms/tok
  （~88 t/s），与 RC201015 的 340/82 相当或略好（符合 CUDA graphs ON）。
- **GPU 闭环**：验证后 `docker rm -f llama-e2e`，`ht-smi` 确认 no process found。

## 7. 镜像验证记录（2026-12-23，RC231607，v1.2.0.1/b13494）

- **版本**：v1.2.0.1 分支 / 引擎 b13494（性能最优线，tg128 110.74 t/s，
  比 v1.2.0 +23%）；二进制树 `~/llama-mars-v1201/build-cmake`
  （libggml-cuda `hccl=1` / `wcuMem=0`，符合 v1.2.0.1「NCCL 保留 + VMM 编译排除」）。
- **新打包规范合规**（2026-12-23 规范，根 AGENTS §2.5 / 技能 §3.5）：
  - `WORKDIR /workspace`——容器默认工作目录 = /workspace ✓（`docker run` 实测 PWD=/workspace）
  - debs-toolchain 可编译环境——gcc/g++/make（11.4.0）+ curl/vim/wget 全在 ✓
  - test-backend-ops 不纳入（用户要求；build.sh `rm -f llama-bin/test-backend-ops` 剔除）✓
- 构建时 sanity：`llama-cli --version` → `1.2.0-dev` ✓
- **推理 e2e**（Qwen3.5-2B-Q4_K_M，`-ngl 99` 单卡 GPU0，llama-server）：`/health` 200 +
  `/v1/chat/completions`（enable_thinking:false）连贯中文回答（finish=stop，48 tok）；
  首请求 prompt eval 2.87 ms/tok / generation 9.89 ms/tok（≈101 t/s，首请求含 warmup；
  官方 tg128 基准 110.74 t/s）。比 RC221649（v1.2.0）首请求 88 t/s 快约 +15%，
  符合 b13494 引擎提升。
- **GPU 闭环**：验证后 `docker rm -f llama-e2e2`，`ht-smi` 确认 no process found。
- **同步状态**：⏸ **待同步**——镜像留构建机（RC231607），**未推 ACR**，
  等用户明确「同步镜像」指令（新规范规则 2：制作与同步分离）。
  （2026-12-28 更新：本镜像被 RC282013 取代，不再同步。）

## 8. 镜像验证记录（2026-12-28，RC282013，版本线归一后）

- **背景**：llama.cpp-mars 版本线归一（1.2.0.1 合并入 1.2.0，main=tag=分支
  `v1.2.0` 同指 074d001，引擎基线 b13494 不变）；本镜像为归一后版本线首个镜像，
  二进制树与 RC231607 相同（`~/llama-mars-v1201/build-cmake`，经
  `LLAMA_BIN_DIR`/`LLAMA_REPO_DIR` 指向），仅 tag 前缀 1.2.0.1→1.2.0。
- **构建时 sanity**：`llama-cli --version` → `1.2.0-dev` ✓；`PWD=/workspace` ✓；
  debs-toolchain（gcc 11.4.0 / make 4.3）+ curl/vim/wget 全在 ✓。
- **符号探针**：镜像内 libggml-cuda NEEDED `libhccl.so`（hccl=1）且 `wcuMem`=0
  ——符合 b13494「NCCL 保留 + VMM 编译排除」预期。
- **推理 e2e**（Qwen3.5-2B-Q4_K_M，`-ngl 99` 单卡 GPU0，llama-server，
  `--device /dev/htcd --device /dev/dri/renderD128`，容器内 curl）：`/health` 200 +
  `/v1/chat/completions`（enable_thinking:false）连贯中文回答（finish=stop，49 tok）；
  首请求 prompt eval 2.42 ms/tok（~414 t/s）/ generation 9.28 ms/tok（~107.7 t/s，
  首请求含 warmup；官方 tg128 基准 110.74 t/s），与 RC231607 相当（同二进制树）。
- **GPU 闭环**：验证后 `docker rm -f llama-e2e-rc282013`，ht-smi 确认无进程。
- **同步状态**：✅ **已发布 ACR**（2026-12-28，老板「进行同步上传」指令后执行：
  docker save|xz → rsync 回工作机 → 解压 → crane push，digest
  sha256:9eca077cfb496cd9f5081f5e8847be9e9dff38c08fea6042dce475314575c141，
  crane ls 核验在位；工作机 tar 已按「推完即释放」删除，构建机 docker +
  /mnt/data1 物料 tar.xz 保留）。
