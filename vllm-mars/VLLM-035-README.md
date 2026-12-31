# VLLM-035-README — vllm-mars 0.35 线镜像（RC200022）

## 发布记录

| 项目 | 日期/内容 |
|------|-----------|
| 镜像构建 | 2026-12-20 |
| ACR 发布 | 2026-12-20（13 层，digest 见 §2） |
| 发布验证 | GPU 冒烟 + 导入探针 + CLI + 生成 e2e（Qwen3.5-4B TP=1，GEN_E2E_OK）+ 媒体扩展探针 |
| 状态 | 已发布（0.35 线；0.36 线见 `VLLM-036-README.md`） |

## 1. 版本特性

- **版本核心**：vLLM 0.35.0（host empty 构建）+ vllm_mars 0.35.0 平台插件 +
  hcoplib 算子库 + pytorch-mars/triton-mars，全部离线安装，单镜像部署 LLM 推理服务。
- **高性能配置**：torch.compile + CUDA graphs（默认，非 enforce_eager）；
  内置 MTP 的模型可启用 MTP 投机解码（`--speculative-config`）。
- **媒体扩展齐备**：torchcodec（视频输入）/ torchvision.io（图像 IO）系统库
  依赖已在镜像内补齐（libjpeg/libpng/libxcb/libfreetype + ffmpeg 库路径）。
- **可编译环境**：gcc/g++/make/libc6-dev 工具链层（triton-mars 运行时 JIT
  编译 host C 模块必需）。
- **全离线**：离线 ENV 已内置（见 §3）；模型权重需预先下载挂载。
- **发布验证**（2026-12-20）：GPU 冒烟（torch matmul）+ 导入探针（版本与 tag
  一致，`vllm.platform_plugins` 含 `mars`）+ CLI rc=0 + 生成 e2e
  （Qwen3.5-4B TP=1，GEN_E2E_OK）+ TORCHCODEC_OK / TORCHVISION_IO_OK。

组件版本一览：

| 组件 | 版本 |
|------|------|
| 操作系统 | ubuntu 22.04（amd64） |
| HPCC SDK | 3.10.2.6 |
| Mars 驱动（用户态） | 3.100.2 |
| Python | 3.12（conda，HPCC 官方发行） |
| torch | 2.13.0+mars3.10.2.6 |
| triton | 3.6.0+mars3.10.2.6torch2.13 |
| vllm（host） | 0.35.0+empty |
| vllm_mars | 0.35.0+g17de166.hpcc3.10.2.6.torch2.13.0 |
| hcoplib | 0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13 |
| transformers | 5.25.1 |
| 运行依赖闭包 | 155 wheel（requirements-image.txt 精确 pin） |

## 2. 拉取镜像

ACR 引用（公网）：

```
registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022
```

- **digest**：`sha256:6201b998b8c099ead199d073fb326b9582aaf0572d240cb6da6fc31f72a9805a`（13 层，2026-12-20 推送）
- VPC 内网引用：把 `registry.cn-shanghai.aliyuncs.com` 换为
  `registry-vpc.cn-shanghai.aliyuncs.com`。

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022
# 或按 digest 拉取（内容寻址核验）：
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars@sha256:6201b998b8c099ead199d073fb326b9582aaf0572d240cb6da6fc31f72a9805a
```

> `RC` 前缀 = 非官方镜像标识（日时分构建）。tag 中 `+` 渲染为 `.`
> （docker/OCI tag 非法字符），对应 wheel 本地版本
> `0.35.0+g17de166.hpcc3.10.2.6.torch2.13.0`。

## 3. 启动容器

Mars 平台 GPU 直通**不用 `--gpus`**（docker 无 GPU runtime），需显式设备节点：
`/dev/htcd`（驱动控制）+ `/dev/dri/renderD*`（每卡一个渲染节点）+ 大共享内存。
设备节点清单在每台宿主机确认：`ls /dev/htcd* /dev/dri/`。

```bash
# 2×Mars GPU 宿主机示例（交互 shell；进入后工作目录为镜像默认目录）
docker run -it --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022

# GPU 冒烟（判过：matmul 数值正常）
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022 \
  python -c "
import torch; assert torch.cuda.is_available()
x = torch.randn(256,256,device='cuda'); print('GPU matmul ok:', float((x@x).sum()))"
```

镜像内置环境变量（无需手动设置）：

```text
HF_HUB_OFFLINE=1
TRANSFORMERS_OFFLINE=1
VLLM_USE_RUST_FRONTEND=0
HPCC_PATH=/opt/hpcc
LD_LIBRARY_PATH=/opt/conda/lib/python3.12/site-packages/torch/lib:/opt/xcb-libs:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib:/opt/hpcc/ffmpeg/lib:/opt/hpcc/ffmpeg/thirdparty/lib
```

关键说明：

- `--shm-size` ≥ 16g（默认 64MB 不够，torch 使用 /dev/shm 快照）；
- 单卡部署：只挂一个渲染节点（如 `--device /dev/dri/renderD128`）并用
  `-e CUDA_VISIBLE_DEVICES=0` 选卡；
- 只传 `/dev/htcd` 不传渲染节点会报 CUDA driver initialization failed。

## 4. 推理服务（全部支持的启动方式）

本镜像共支持 3 种启动方式（模型路径按实际替换；各方式注记验证等级）：

1. **普通服务启动**（`vllm serve`，OpenAI 兼容 API，无投机解码；
   torch.compile + CUDA graphs 默认开启）：

   ```bash
   docker run -d --name vllm-serve \
     --device /dev/htcd \
     --device /dev/dri/renderD128 \
     --device /dev/dri/renderD129 \
     --shm-size=16g \
     -v /path/to/models:/models \
     -p 8000:8000 \
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022 \
     vllm serve /models/Qwen3.5-4B \
     --served-model-name qwen35 \
     --max-model-len 8192 \
     --gpu-memory-utilization 0.90 \
     --trust-remote-code \
     --port 8000
   ```

   注：单卡 TP=1 示例（Qwen3.5-4B）；双卡大模型（如 Qwen4-35B-A3B）加
   `--tensor-parallel-size 2`。验证：0.35 线真机实测（宿主机矩阵
   2026-12-26）；镜像容器内 serve 未单独实测（镜像发布验证 = CLI + 离线 e2e）。

2. **MTP 投机解码启动**（内置 MTP 的模型，如 Qwen3.5/3.8/Qwen4 系列；
   追加投机解码参数，docker 包装同方式 1）：

   ```bash
   vllm serve /models/Qwen4-35B-A3B \
     --served-model-name qwen4 \
     --tensor-parallel-size 2 \
     --max-model-len 8192 \
     --gpu-memory-utilization 0.90 \
     --trust-remote-code \
     --speculative-config '{"method":"mtp","num_speculative_tokens":2}' \
     --port 8000
   ```

   注：0.35 线真机实测（Qwen3.5-4B 等内置 MTP 模型，MTP 接受长度
   2.96，宿主机矩阵）；镜像容器内未单独实测。

3. **离线批量推理**（python API `LLM().generate()`，非常驻服务；脚本必须
   带 `if __name__ == "__main__":` 守卫——vllm V1 spawn 会重入主模块）：

   ```bash
   docker run --rm \
     --device /dev/htcd \
     --device /dev/dri/renderD128 \
     --device /dev/dri/renderD129 \
     --shm-size=16g \
     -v /path/to/models:/models \
     -v $PWD/gen_e2e.py:/gen_e2e.py:ro \
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022 \
     python /gen_e2e.py
   ```

   注：镜像发布验证脚本即此方式（本目录 `gen_e2e.py`，Qwen3.5-4B TP=1）。
   验证：镜像内实测（RC200022，GEN_E2E_OK）。

方式 1/2 服务就绪（`/health` 返回 200）后请求示例：

```bash
curl -s http://127.0.0.1:8000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen35","messages":[{"role":"user","content":"你好"}],"max_tokens":64}'
```

## 5. 性能测试

**历史版本数据未存**：本镜像发布时（2026-12-20）的验证项为生成 e2e
（Qwen3.5-4B TP=1），未做容器内 C1 1K/1K 基准测试；镜像容器内 C1 1K/1K
历史数据未存档。

参考数据（非本镜像容器内实测）：同版本线宿主机 Python 环境（vllm035-venv，
0.35.0 线，2026-12-26）性能实测，其中 Qwen3.5-4B TP=1、C1、1024×1024
（text 通道，CUDA graphs ON + MTP）终端输出摘录：

```text
============ Serving Benchmark Result ============
Successful requests:                     1
Failed requests:                         0
Maximum request concurrency:             1
Benchmark duration (s):                  4.21
Total input tokens:                      1024
Total generated tokens:                  1024
Request throughput (req/s):              0.24
Output token throughput (tok/s):         243.26
Peak output token throughput (tok/s):    85.00
Total token throughput (tok/s):          486.51
---------------Time to First Token----------------
Mean TTFT (ms):                          102.59
-----Time per Output Token (excl. 1st token)------
Mean TPOT (ms):                          4.01
---------------Inter-token Latency----------------
Mean ITL (ms):                           11.87
---------------Speculative Decoding---------------
Acceptance rate (%):                     97.83
Acceptance length:                       2.96
==================================================
```

> 上述数据来自宿主机 Python 环境（与镜像同版本线组件），仅供量级参考；
> 复现请在容器内执行以下命令（serve 已按 §4 启动）：

```bash
vllm bench serve \
  --host 127.0.0.1 \
  --port 8000 \
  --endpoint /v1/completions \
  --model /models/Qwen3.5-4B \
  --dataset-name random \
  --random-input-len 1024 \
  --random-output-len 1024 \
  --max-concurrency 1 \
  --num-prompts 1 \
  --ignore-eos
```

## 6. 注意事项

- **宿主机必须已装配套 Mars 内核驱动**：镜像内仅用户态驱动；
- 设备节点按宿主机实际确认（`ls /dev/htcd* /dev/dri/`），不同宿主机渲染
  节点编号可能不同；
- 全离线设计：镜像内无联网下载路径，模型权重需预先挂载；transformers 5.x
  的 hub-kernel 拉取已用 `USE_HUB_KERNELS=NO` 规避（omni 线镜像内置；本
  镜像部署 transformers 原生模型时如遇 orchestrator 报错可同样注入该 ENV）；
- 高性能配置 = torch.compile + CUDA graphs（默认）；`--enforce-eager` 仅
  用于调试，性能测试不采 eager 配置；
- 低并发首请求 TTFT 偏高属冷启动开销（JIT/图捕获首触代价），建议预热后多跑几次、取最大值作为结果；
- 停止服务请按进程/容器正常删除，避免 GPU 上下文残留（`docker rm -f` 后
  用宿主机 `ht-smi` 复核显存归零）；
- 多模态/diffusion 负载请使用 `vllm-omni-mars` 派生镜像（见
  `../vllm-omni-mars/VLLM-OMNI-035-README.md`），omni 与 host 版本时代强
  绑定，禁止跨版本线混搭。
