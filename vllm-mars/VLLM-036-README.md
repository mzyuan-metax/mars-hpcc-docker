# VLLM-036-README — vllm-mars 0.36 线镜像（RC270015，当前主力）

## 发布记录

| 项目 | 日期/内容 |
|------|-----------|
| 镜像构建 | 2026-12-27 |
| ACR 发布 | 2026-12-27 14:17（digest 见 §2） |
| 性能实测 | 2026-12-27（见 §5） |
| 状态 | 当前主力镜像（0.35 线见 `VLLM-035-README.md`） |

## 1. 版本特性

- **版本核心**：vLLM 0.36.0（host empty 构建）+ vllm_mars 0.36.0 平台插件 +
  hcoplib 0.4.18 + eco 内核（13 件）+ meteorjson，闭包 141 pin 精确锁定。
- **Qwen4-35B-A3B 全链路打通**：Qwen4MoeForConditionalGeneration 生产名
  注册、QSA 稀疏分页注意力、MTP 投机解码（0.36 原生拒绝采样）——双卡
  TP=2 完整服务与基准测试在案。
- **Qwen3.8-27B**（VLM + 内置 MTP，GDN 线性注意力 + 全注意力混合）tp1
  基准与生成 e2e 通过。
- **打包规范合规**：`WORKDIR /workspace`（进容器即工作目录）；全离线
  （离线 ENV 见 §3）。
- **Dockerfile 位置**：0.36 线 Dockerfile 随 vLLM-mars 仓 `v0.36.0-dev`
  分支 `mars/docker/` 维护（本仓 `vllm-mars/` 目录保留 0.35 线定义 +
  deb 工具包来源）。
- **发布验证**（2026-12-27）：构建时验证 + 无卡探针 + GPU 冒烟 +
  Qwen3.8-27B tp1（bench 24/25 指标 |Δ|≤5% + gen_e2e OK）+
  Qwen4-35B-A3B tp2（深预热复测通过：c1 ±1.3% / c8 ±4% / c16 -5.6% /
  c64 +15.8% / 256x256 -0.8%，低并发偏差为冷启动开销，已确认非栈回归）。

组件版本一览：

| 组件 | 版本 |
|------|------|
| 操作系统 | ubuntu 22.04（amd64） |
| HPCC SDK | 3.10.2.6 |
| Mars 驱动（用户态） | 3.100.2 |
| Python | 3.12（conda，HPCC 官方发行） |
| torch | 2.13.0+mars3.10.2.6 |
| triton | 3.6.0+mars3.10.2.6torch2.13 |
| vllm（host） | 0.36.0（empty） |
| vllm_mars | 0.36.0+hpcc3.10.2.6.torch2.13.0（分支 tip 重建版 2aa5b1c0） |
| hcoplib | 0.4.18+ge95d202 |
| eco 内核 | 13 件 + meteorjson |
| 运行依赖闭包 | 141 pin（精确锁定） |

## 2. 拉取镜像

ACR 引用（公网）：

```
registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015
```

- **digest**：`sha256:8dbddecb5e967d9e46654f93155f13330f1fbc8acbb01d8d36d2edcdec44d91f`（2026-12-27 14:17 推送）
- VPC 内网引用：把 `registry.cn-shanghai.aliyuncs.com` 换为
  `registry-vpc.cn-shanghai.aliyuncs.com`。

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015
# 或按 digest 拉取（内容寻址核验）：
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars@sha256:8dbddecb5e967d9e46654f93155f13330f1fbc8acbb01d8d36d2edcdec44d91f
```

> `RC` 前缀 = 非官方镜像标识（日时分构建）。tag 中 `+` 渲染为 `.`
> （docker/OCI tag 非法字符）。

## 3. 启动容器

Mars 平台 GPU 直通**不用 `--gpus`**（docker 无 GPU runtime），需显式设备节点：
`/dev/htcd`（驱动控制）+ `/dev/dri/renderD*`（每卡一个渲染节点）+ 大共享内存。
设备节点清单在每台宿主机确认：`ls /dev/htcd* /dev/dri/`。

```bash
# 2×Mars GPU 宿主机示例（交互 shell；进入后工作目录 /workspace）
docker run -it --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015

# GPU 冒烟（判过：matmul 数值正常）
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015 \
  python -c "
import torch; assert torch.cuda.is_available()
x = torch.randn(256,256,device='cuda'); print('GPU matmul ok:', float((x@x).sum()))"
```

镜像内置环境变量（无需手动设置）：

```text
HF_HUB_OFFLINE=1
TRANSFORMERS_OFFLINE=1
VLLM_USE_RUST_FRONTEND=0
USE_PRECOMPILED_KERNEL=1
VLLM_WORKER_MULTIPROC_METHOD=spawn
HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3
HPCC_PATH=/opt/hpcc
LD_LIBRARY_PATH=/opt/conda/lib/python3.12/site-packages/torch/lib:/opt/xcb-libs:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib:/opt/hpcc/ffmpeg/lib:/opt/hpcc/ffmpeg/thirdparty/lib
```

关键说明：

- `--shm-size` ≥ 16g（默认 64MB 不够，torch 使用 /dev/shm 快照）；
- 单卡部署：只挂一个渲染节点（如 `--device /dev/dri/renderD128`）并用
  `-e CUDA_VISIBLE_DEVICES=0` 选卡；
- 镜像自带 gcc/g++/make 工具链层（triton-mars 运行时 JIT 必需，勿删）；
- `LD_LIBRARY_PATH` 已含 ffmpeg 库路径（torchcodec/torchvision.io 可用）。

## 4. 推理服务（全部支持的启动方式）

本镜像共支持 3 种启动方式（1–3）+ 2 项模型级能力（4–5，随启动方式自动
生效；模型路径按实际替换；各项注记验证等级）：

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
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015 \
     vllm serve /models/Qwen3.8-27B \
     --served-model-name qwen38 \
     --tensor-parallel-size 1 \
     --max-model-len 8192 \
     --gpu-memory-utilization 0.90 \
     --trust-remote-code \
     --max-num-seqs 24 \
     --port 8000
   ```

   注：Qwen3.8-27B 单卡实测配置——`--max-num-seqs 24` 为单卡必需（GDN/Mamba
   cache 预算下默认 256 会 CUDA graph capture 失败）；Qwen4-35B-A3B 双卡改用
   `--tensor-parallel-size 2` 并去掉 `--max-num-seqs`。验证：镜像内实测
   （RC270015，Qwen3.8-27B tp1 基准 24/25 指标 |Δ|≤5%）。

2. **MTP 投机解码启动**（内置 MTP 的模型，如 Qwen3.5/3.8/Qwen4 系列；
   0.36 原生拒绝采样，docker 包装同方式 1）：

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

   注：镜像内实测（RC270015，Qwen4-35B-A3B tp2 容器基准 MTP 接受长度
   3.0）；0.36 线性能矩阵 MTP 档与 issue #4 W8A8 MTP 实证在案。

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
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015 \
     python /gen_e2e.py
   ```

   注：镜像发布验证即此方式（gen_e2e.py 见本目录，按模型改路径/参数）。
   验证：镜像内实测（RC270015，Qwen3.8-27B tp1，GEN_E2E_OK）。

模型级支持（无专属启动参数，随方式 1/2 自动生效）：

4. **W8A8 量化检查点**（compressed-tensors）直接 serve，无需额外参数。
   注：0.36 线真机实证（Qwen3-32B.w8a8 tp2 输出吞吐 ×1.25–1.83 vs fp16）；
   镜像容器内未单独实测。
5. **VLM 多模态请求**（`/v1/chat/completions` + 图像输入；Qwen3.8/Qwen4
   均为 VLM 模型）。注：0.36 线真机矩阵 mm224 组实证；镜像容器内未单独
   实测（镜像基准为 text 通道）。

方式 1/2 服务就绪（`/health` 返回 200）后请求示例：

```bash
curl -s http://127.0.0.1:8000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen38","messages":[{"role":"user","content":"你好"}],"max_tokens":64}'
```

## 5. 性能测试

测量条件：真机 Mars GPU 双卡（TP=2）、容器内执行、C=1 单流、输入/输出
1024×1024、CUDA graphs ON（torch.compile，非 enforce_eager）、MTP 投机解码
启用（`num_speculative_tokens=2`）、模型 Qwen4-35B-A3B、
`--max-model-len 8192`、`--gpu-memory-utilization 0.90`、2026-12-27 实测
（服务启动后按 c1→c2→c4→c8→c16 序列预热）、镜像 RC270015。

serve 启动命令见 §4。容器内执行命令：

```bash
vllm bench serve \
  --host 127.0.0.1 \
  --port 8000 \
  --endpoint /v1/completions \
  --model /models/Qwen4-35B-A3B \
  --dataset-name random \
  --random-input-len 1024 \
  --random-output-len 1024 \
  --max-concurrency 1 \
  --num-prompts 1 \
  --ignore-eos \
  --save-result \
  --result-dir /bench \
  --result-filename /bench/c1_1024x1024.json
```

终端输出（数值为该 run `--save-result` 原始输出逐字段转录，来源见下）：

```text
============ Serving Benchmark Result ============
Successful requests:                     1
Failed requests:                         0
Maximum request concurrency:             1
Benchmark duration (s):                  5.68
Total input tokens:                      915
Total generated tokens:                  1024
Request throughput (req/s):              0.18
Output token throughput (tok/s):         180.12
Total token throughput (tok/s):          341.08
---------------Time to First Token----------------
Mean TTFT (ms):                          180.14
Median TTFT (ms):                        180.14
P99 TTFT (ms):                           180.14
-----Time per Output Token (excl. 1st token)------
Mean TPOT (ms):                          5.38
Median TPOT (ms):                        5.38
P99 TPOT (ms):                           5.38
---------------Inter-token Latency----------------
Mean ITL (ms):                           16.14
Median ITL (ms):                         16.09
P99 ITL (ms):                            17.47
---------------Speculative Decoding---------------
Acceptance rate (%):                     100.00
Acceptance length:                       3.00
Drafts:                                  341
Draft tokens:                            682
Accepted tokens:                         682
Verified tokens:                         682
==================================================
```

> 数据来源：`docker-036/results_qwen4_tp2_deepwarm/Qwen4-35B-A3B_tp2_io1024x1024_c1_text.json`
> （run 时间戳 20261227-050926，镜像 RC270015）；该批次终端记录未单独存档，
> 上表为原始输出字段级转录，可按来源路径复核。输入 tokens 915 为 random
> 数据集 1024 目标长度下的实际采样值。

## 6. 注意事项

- **Release 附件 wheel 教训**：vLLM-mars 仓 v0.36.0 Release 附件 wheel 曾
  发现缺 `hcHostAlloc_v0` 映射（构建树 divergence），SDK 3.10.2.6 上
  `vllm serve` 插件加载即崩——2026-12-27 附件已替换为分支 tip 重建版
  2aa5b1c0（双端 sha256 回读一致）。从 Release 取 wheel 部署时先核对
  sha256；
- **`vllm bench serve` 结果落盘后进程可能不退出**：htkw 队列拆除重试争用
  （驱动层已知行为，与客户端代码无关）——基准脚本采用「结果文件出现即按
  PID kill」对策，勿用 `pkill -f`；
- **低并发首请求 TTFT 偏高 = 冷启动开销**（JIT/图捕获首触代价）：建议预热后
  多跑几次、取最大值作为结果，报告区分冷启动与稳态；
- Qwen3.8-27B 单卡须 `--max-num-seqs 24`（Mamba cache block 预算）；
- 宿主机必须已装配套 Mars 内核驱动；设备节点按宿主机实际确认；
- 全离线设计：模型权重需预先挂载；
- 多模态/diffusion 负载请使用派生 omni 镜像；omni 版本线必须与 host
  vllm/vllm_mars 时代一致（当前 omni 发布线为 0.35，见
  `../vllm-omni-mars/VLLM-OMNI-035-README.md`；0.36 线 omni 镜像待发布）。
