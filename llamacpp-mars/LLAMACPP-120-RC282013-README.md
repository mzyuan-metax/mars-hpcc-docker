# LLAMACPP-120-RC282013-README — llama.cpp-mars 1.2.0 线镜像（版本线归一，当前主力）

> llama.cpp-mars v1.2.0 线（版本归一后）首个发布镜像。构建 2026-12-28、发布 ACR
> 2026-12-28；性能基准实测 2026-12-30（§5）。

## 1. 版本特性

- **版本线归一后首个镜像**：llama.cpp-mars v1.2.0 线（上游 1.2.0 基线，mars 内部
  迭代号 1.2.0.1 已归并入 1.2.0），引擎基线 b13494。
- **性能最优线**：NCCL→HCCL 保留（多卡 tensor-split AllReduce 经 cu-bridge 跑在
  HCCL 上）+ VMM 编译排除；CUDA graphs 默认开启。
- **打包规范合规**（2026-12-23 规范）：`WORKDIR /workspace` + debs-toolchain 可编译
  环境（gcc/g++/make + 媒体库）+ curl/vim/wget。
- 不含 test-backend-ops（按用户要求；验证门禁 = 构建 sanity + 符号探针 + 推理 e2e）。
- 发布时验证记录：`llama-cli --version` → 1.2.0-dev；`PWD=/workspace`；工具链全在；
  libggml-cuda 符号探针（NEEDED libhccl=1、wcuMem=0，符合「NCCL 保留 + VMM 排除」
  预期）；Qwen3.5-2B-Q4_K_M 单卡推理 e2e `/health` 200 + 连贯回答（finish=stop，
  首请求 pp ~414 / tg ~107.7 t/s）。
- 与 RC231607（1.2.0.1 前缀，已构建+验证但未推 ACR）内容相同——tag 前缀
  1.2.0.1→1.2.0 对齐归一版本线；RC201015/RC221649 为更早引擎树的历史版本。

## 2. 拉取镜像

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013
```

- **digest**：`sha256:9eca077cfb496cd9f5081f5e8847be9e9dff38c08fea6042dce475314575c141`
- VPC 内网拉取：`registry-vpc.cn-shanghai.aliyuncs.com` 同路径。
- 组件：HPCC SDK 3.10.2.6（全量安装）/ Mars 驱动 3.100.2（仅用户态 umd）/
  llama.cpp-mars v1.2.0 线（引擎 b13494）。镜像内容 ~6.76GB（展开 ~19.4GB）。

## 3. 启动容器

```bash
docker run -it --rm \
  --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013
```

- 进入容器默认工作目录 `/workspace`；llama 系列二进制在 `/opt/llama`（已入 PATH，
  可直接 `llama-server` / `llama-cli` / `llama-bench` / `llama-quantize`）。
- 设备节点按宿主机实际清单核对（`ls /dev/htcd* /dev/dri/`）；单卡任务挂一个
  renderD 节点即可，双卡机两个都挂。
- gcc/g++/make 工具链在位（可自行编译扩展；triton 类运行时 JIT 亦可用）。

## 4. 推理服务（以 Qwen4-35B-A3B 为例；换模型按同模式替换路径/flags）

```bash
docker run -d --name llamacpp \
  --device /dev/htcd --device /dev/dri/renderD128 \
  --shm-size=16g -p 8080:8080 \
  -v /path/to/models/Qwen4-35B-A3B-GGUF:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-server -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
    -ngl 99 --host 0.0.0.0 --port 8080
```

- 示例模型可换（任意 GGUF 量化/型号）；`-m` 必须指向具体 `.gguf` 文件（目录不被
  扫描，分片命名 `model-XXXXX-of-YYYYY.gguf` 例外）。
- OpenAI 接口 `/v1/chat/completions`、健康检查 `/health`。
- thinking 模型（Qwen4/Qwen3.5 等）默认输出落 reasoning 字段；要直接答案请求带
  `"chat_template_kwargs": {"enable_thinking": false}`。
- MTP 自投机解码可用：`--spec-type draft-mtp`（GGUF 内嵌 MTP 张量时自动检测；
  须显式 `-c`/`--ctx-size`，MTP 使 KV 翻倍）。

## 5. 性能测试（C=1，1K-in/1K-out，graph decode ON——构建默认）

命令（真机 Mars GPU 单卡 GPU0、容器内、C=1 单流、`-r 2` 两跑、CUDA graphs ON
为构建默认；2026-12-30 实测）：

```bash
docker run --rm \
  --device /dev/htcd --device /dev/dri/renderD128 --shm-size=16g \
  -v /path/to/models/Qwen4-35B-A3B-GGUF:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-bench -m /models/Qwen4-35B-A3B-Q4_K_M.gguf -ngl 99 -p 1024 -n 1024 -r 2
```

终端真实输出（按仓库红线脱敏：GPU 型号泛称化；启动初期共享机争用的队列创建
重试日志行已剔除，运行以 rc=0 结束）：

```
ggml_cuda_init: found 1 HPCC devices (Total VRAM: 65120 MiB):
  Device 0: Mars GPU, HPCC (CDNA3-compat 0x942), VMM: no, Wave Size: 64, VRAM: 65120 MiB
load_backend: loaded HPCC backend from /opt/llama/libggml-cuda.so
load_backend: loaded CPU backend from /opt/llama/libggml-cpu.so
| model                          |       size |     params | backend    | ngl |            test |                  t/s |
| ------------------------------ | ---------: | ---------: | ---------- | --: | --------------: | -------------------: |
| qwen4exp 35B.A3B Q4_K - Medium |  33.59 GiB |    56.38 B | HPCC       |  99 |          pp1024 |      1563.15 ± 37.36 |
| qwen4exp 35B.A3B Q4_K - Medium |  33.59 GiB |    56.38 B | HPCC       |  99 |          tg1024 |         37.25 ± 0.01 |

build: unknown (0)
```

- 判读：pp1024 **1563.15 t/s**、tg1024 **37.25 t/s**（±为两跑偏差，tg 极稳定）；
  设备行 `VMM: no` 实证 VMM 编译排除口径、Wave Size 64。
- 测量条件：单卡钉 GPU0、gpu-run 队列窗口（rc=0）、共享真机（启动初期出现数次
  队列创建超时重试后自行恢复，为共享机争用签名，不影响结果有效性）。
- 历史对照（台账口径）：v1.2.0 初版 pp512 1472.84 / tg128 30.54 → graphs ON
  tg128 33.38 → 本镜像引擎 b13494 1K/1K 口径如上（单卡解码较 v1.2.0 初版 +23%）。

## 6. 注意事项

- 已知限制：FA 仅 f16×f16 KV 组合；`token_embd`（q6_K）回退 CPU（host 缓冲限制）；
  VMM 编译排除 → `--split-mode row` 不可用（多卡走 tensor-split，HCCL 已启用）；
  不含 test-backend-ops（算子级验证请用 ggml-mars 同源门禁或自行构树）。
- 停服务：`ss -ltnp` 找 PID 精确 kill（禁 `pkill -f` 模式匹配，会误杀 ssh 会话）；
  测毕 `ht-smi` 复核 GPU 无残留进程（共享真机纪律：排队不抢卡、一卡一任务）。
- 卸载：`docker rmi <image>` 即可（镜像自足，宿主机无残留）。
- 门控：无特殊门控；`HPCC_PATH`/`LD_LIBRARY_PATH`/PATH 已由镜像 ENV 内置；
  容器内仅用户态驱动，宿主机须已装配套 Mars 内核驱动。
- 二进制 RPATH 兼容：镜像内 `/opt/hpcc-3.10.2` 软链已内置（指向 `/opt/hpcc`），
  自带库经 `LD_LIBRARY_PATH=/opt/llama` 解析，无需额外设置。
