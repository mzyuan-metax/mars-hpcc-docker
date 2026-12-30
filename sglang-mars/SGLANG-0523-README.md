# SGLANG-0523-README — sglang-mars 0.5.23 线 A3 配置镜像

> 发布记录：镜像 tag `0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935`；
> 代码态 sglang-mars `origin/0.5.23`；发布 2026-12-29/30。
> 姊妹文档：`SGLANG-100-README.md`（1.0.0 线）。
> 线内历史：RC201437（2026-12-20 首发、已发布 ACR）被本 RC291935 取代——台账见
> `sglang-mars/AGENTS.md` §4 与主 README 清单；旧镜像无本文件所述 A3 栈（无 auto-warmup、
> 无 conv1d native 路由），性能/行为以本文件为准的部署请使用 RC291935+。

## 1. 版本特性

- **版本线**：sglang-mars 0.5.23（厂商适配命名转换线：边界感知符号转换 + hpcc 适配集）。
- **镜像内容**：sglang wheel `0.5.23+mars3.10.2.6`（py3-none-any，真机构建）+ A3 优化栈：
  - triton GDN 路由（A3 基准口径：linear-attn prefill/decode/verify 全 triton + mamba-ssm bf16）；
  - conv1d native 路由（hpcc 门控——kernel 级 ~8x，e2e 中性，parity = 1 bf16 ULP + conv states 逐位一致）；
  - **启动自动 prefill_shapes warmup（默认启用、零参数**——64..32K 共 18 形状，消解 per-process 首调税与 per-shape JIT，首请求 TTFT 13-16x 改善）；
  - QSA tilelang 快速路径、PLE host-table pin_memory 路由、moe_align/JIT 兼容修复链等（PR #9-#25 全栈）。
- **依赖栈**：torch 2.13.0+mars / triton 3.6.0+mars / flashinfer 0.2.6+mars（含 gdn 状态契约注入）/ hcoplib 0.4.17 / sgl-kernel 0.4.4（纯 Python API 层）/ tilelang 0.1.13+mars（**pip 闭包 = A3 真机验证基线**，见 §6）。
- **SDK 口径**：HTHPCC SDK ≥ 3.8.2（最低兼容约束；镜像内组件为对应 SDK 用户态配套）。
- **验证门禁**：镜像稳态 vs 源码稳态基准门 PASS（C1 三格 ratio 1.00-1.01）+ 镜像级 15 点性能矩阵（C1/2/3/4/8 × 3 尺寸）+ GPU 冒烟/导入探针/生成探针 + 镜像内 auto-warmup 实证。
- **发布**：ACR digest `sha256:95467ce4fdb16e78499138dbb95090fc93b0079c2b54de9e7227ba51993eecec`；sglang-mars tag/Release `v0.5.23.1`（附 wheel）；Gitee 已同步。

## 2. 拉取镜像

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935

# digest 核验（可选，crane 或 docker inspect）
crane digest registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935
# 预期输出：
# sha256:95467ce4fdb16e78499138dbb95090fc93b0079c2b54de9e7227ba51993eecec
```

## 3. 启动容器

GPU 设备节点映射 + 大 shm + 模型目录挂载（tp=2 需两卡；单卡模型改挂一卡设备）：

```bash
docker run -it \
  --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g \
  -v /path/to/models:/mnt/data1/models:ro \
  -p 30000:30000 \
  registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935 \
  bash
```

镜像 ENV 已预置（离线与平台门）：`HF_HUB_OFFLINE=1`、`TRANSFORMERS_OFFLINE=1`、`SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1`、`HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3`、`SGLANG_GDN_CHUNK_H_NUM_STAGES=1`、`LD_LIBRARY_PATH`。宿主机需已装配套 Mars 内核驱动（镜像内仅用户态）。

## 4. 推理服务（以 Qwen4-35B-A3B 为例；换模型按同模式替换路径/flags）

容器内启动（A3 口径——**warmup 零参数自动跑**，启动日志可见 `Running default serving-shape warmup (prefill_shapes)...`）：

```bash
python -m sglang.launch_server \
  --model-path /mnt/data1/models/Qwen4-35B-A3B --host 0.0.0.0 --port 30000 --tp 2 \
  --trust-remote-code --disable-prefill-cuda-graph --cuda-graph-max-bs-decode 2 \
  --mem-fraction-static 0.733 \
  --attention-backend triton \
  --linear-attn-prefill-backend triton --linear-attn-decode-backend triton \
  --linear-attn-verify-backend triton --mamba-ssm-dtype bfloat16 \
  --speculative-algorithm NEXTN --speculative-num-steps 3 \
  --speculative-eagle-topk 1 --speculative-num-draft-tokens 4 \
  --disable-fast-image-processor \
  --json-model-override-args '{"text_config":{"ple_offload_embedding":true,"ple_offload_backend":"pinned"}}'
```

验证（服务就绪后，curl OpenAI 兼容接口）：

```bash
curl -s http://127.0.0.1:30000/v1/chat/completions -H "Content-Type: application/json" -d '{
  "model": "default",
  "messages": [{"role": "user", "content": "The capital of France is"}],
  "max_tokens": 16, "temperature": 0
}'
```

预期输出：`choices[0].message.content` 为连贯续写（镜像内实测 /generate 探针原文：`" Paris. The capital of France is not London. Therefore, the capital of France"`——连贯、确定性）。首请求即温级 TTFT（auto-warmup 已消解首调税）。

## 5. 性能测试（C=1，1K-in/1K-out，graph decode ON + MTP——部署口径）

镜像内 bench 命令（⑥ 镜像级测试实测所用命令原文）：

```bash
/opt/conda/bin/python -m sglang.bench_serving --random-input-len 1024 --random-output-len 1024 \
  --max-concurrency 1 --num-prompts 1 --backend sglang --host 127.0.0.1 --port 30000 \
  --dataset-name random --random-range-ratio 1.0 --request-rate inf \
  --dataset-path /mnt/data1/datasets/ShareGPT_V3_unfiltered_cleaned_split.json
```

终端真实输出（RC291935 镜像内 raw 日志原文，未删改）：

```text
============ Serving Benchmark Result ============
Backend:                                 sglang    
Traffic request rate:                    inf       
Max request concurrency:                 1         
Successful requests:                     1         
Benchmark duration (s):                  7.07      
Total input tokens:                      1024      
Total input text tokens:                 1024      
Total generated tokens:                  1024      
Total generated tokens (retokenized):    1024      
Request throughput (req/s):              0.14      
Input token throughput (tok/s):          144.74    
Output token throughput (tok/s):         144.74    
Peak output token throughput (tok/s):    150.00    
Peak concurrent requests:                1         
Total token throughput (tok/s):          289.48    
Concurrency:                             0.99      
Accept length:                           3.92      
----------------End-to-End Latency----------------
Mean E2E Latency (ms):                   7037.84   
Median E2E Latency (ms):                 7037.84   
P90 E2E Latency (ms):                    7037.84   
P95 E2E Latency (ms):                    7037.84   
P99 E2E Latency (ms):                    7037.84   
---------------Time to First Token----------------
Mean TTFT (ms):                          135.94    
Median TTFT (ms):                        135.94    
P90 TTFT (ms):                           135.94    
P95 TTFT (ms):                           135.94    
P99 TTFT (ms):                           135.94    
-----Time per Output Token (excl. 1st token)------
Mean TPOT (ms):                          6.75      
Median TPOT (ms):                        6.75      
P90 TPOT (ms):                           6.75      
P95 TPOT (ms):                           6.75      
P99 TPOT (ms):                           6.75      
---------------Inter-Token Latency----------------
Mean ITL (ms):                           6.75      
Median ITL (ms):                         6.69      
P90 ITL (ms):                            6.79      
P95 ITL (ms):                            6.82      
P99 ITL (ms):                            8.87      
Max ITL (ms):                            14.16     
==================================================
```

解读：C=1 单流 = 144.74 tok/s 输出吞吐、TTFT 135.94 ms、TPOT/ITL ≈ 6.7 ms、MTP accept length 3.92。全并发矩阵（C1/2/3/4/8 × 3 尺寸）CSV 与 raw 日志归档于数据仓 `projects/sglang-mars/data/item85-image-release/`。

## 6. 注意事项

- **tilelang 必须在 pip 闭包内**（镜像已含 0.1.13+mars）：缺包时 QSA decode 快速路径**静默回退** torch einsum——itl 慢 ~2.35x、吞吐差 2.3x+（历史镜像构建教训，基准门拦截）。自检：容器内 `python -c "import tilelang"`。
- **warmup 自动启用、零参数**：启动即跑 prefill_shapes（64..32K 18 形状）；共享/繁忙机逃生口 `--skip-server-warmup`（代价：首真实请求承担 JIT/首调税）。
- **bench CLI 模块路径**：0.5.23 = `sglang.bench_serving`（1.0.x 线为 `sglang.benchmark.serving`——两线不同，见 SGLANG-100-README）。
- **模型/挂载**：Qwen4-35B-A3B 需 tp=2（~70GB bf16，物理约束）；0523 线 PLE 需 `--json-model-override-args`（pinned 后端）+ `--disable-fast-image-processor`。
- **flashinfer 兼容层**：stub 特性（FP4 量化、TRTLLM MoE、MNNVL 通信等）调用抛 NotImplementedError——核心 LLM 服务路径（triton backend）不依赖。
- **pynvml 未随镜像**：bench_serving 可选 import（缺失仅告警、不影响服务与基准）。
- **测试口径**：graphs-OFF / eager 档不在口径内（部署不用）；基准对比 = C=1 调优口径、每条件 3 次×max。
- KV pool：`max_total_num_tokens=447872`（mem-frac 0.733 下）——超长单请求受 KV pool 约束（服务日志会提示）。
