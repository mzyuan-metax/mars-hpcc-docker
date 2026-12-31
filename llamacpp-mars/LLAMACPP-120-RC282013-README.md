# LLAMACPP-120-RC282013-README — llama.cpp-mars 1.2.0 线镜像（当前主力）

## 发布记录

| 项目 | 日期/内容 |
|------|-----------|
| 镜像构建 | 2026-12-28 |
| ACR 发布 | 2026-12-28 |
| 性能实测 | 2026-12-30（见 §5） |
| 状态 | 当前主力镜像 |

## 1. 版本特性

- llama.cpp-mars v1.2.0 线首个发布镜像（上游 1.2.0 基线，引擎 b13494；mars 内部
  迭代号 1.2.0.1 已归并入 1.2.0）。
- 性能最优配置：NCCL→HCCL 保留（多卡 tensor-split AllReduce 经 cu-bridge 跑在
  HCCL 上）+ VMM 编译排除；CUDA graphs 默认开启。
- 打包规范合规：`WORKDIR /workspace` + 可编译环境（gcc/g++/make + 媒体库）+
  curl/vim/wget。
- 不含 test-backend-ops；验证 = 构建 sanity + 符号探针 + 推理 e2e。
- 发布时验证记录：`llama-cli --version` → 1.2.0-dev；`PWD=/workspace`；工具链全在；
  libggml-cuda 符号探针（NEEDED libhccl=1、wcuMem=0，符合「NCCL 保留 + VMM 排除」
  预期）；Qwen3.5-2B-Q4_K_M 单卡推理 e2e `/health` 200 + 连贯回答（finish=stop，
  首请求 pp ~414 / tg ~107.7 t/s）。
- 与 RC231607（1.2.0.1 前缀，已构建+验证但未推 ACR）内容相同；RC201015/RC221649
  为更早引擎树的历史版本。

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
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013
```

镜像内置环境变量（无需手动设置）：

```text
HPCC_PATH=/opt/hpcc
PATH=/opt/llama:/opt/htdriver/bin:/opt/hpcc/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
LD_LIBRARY_PATH=/opt/llama:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib
```

- 进入容器默认工作目录 `/workspace`；llama 系列二进制在 `/opt/llama`（已入 PATH，
  可直接 `llama-server` / `llama-cli` / `llama-bench` / `llama-quantize`）。
- 设备节点按宿主机实际清单核对（`ls /dev/htcd* /dev/dri/`）；单卡任务挂一个
  renderD 节点即可，双卡机两个都挂。

## 4. 全部支持启动方式

核证等级标注：【镜像内实测】= 本镜像真机实测有档；【源码级核证】= 引擎源码
字段级核证；【引擎级真机实测】= 同引擎线真机实测（非本镜像内复跑）；
【占位待补充】= 镜像内核证待真机恢复补核。

1. **OpenAI 兼容推理服务（llama-server）**【镜像内实测】

```bash
docker run -d --name llamacpp \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  -p 8080:8080 \
  -v /path/to/models/Qwen4-35B-A3B-GGUF:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-server \
  -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
  -ngl 99 \
  --host 0.0.0.0 \
  --port 8080
```

   - OpenAI 接口 `/v1/chat/completions`、健康检查 `/health`。
   - thinking 模型（Qwen4/Qwen3.5 等）默认输出落 reasoning 字段；要直接答案
     请求带 `"chat_template_kwargs": {"enable_thinking": false}`。

2. **原生 API 服务（llama-server 内建）**【源码级核证】

   - 启动命令同方式 1；llama-server 内建原生接口 `/api/generate`、`/api/chat`、
     `/api/embed` 等。

3. **多模态服务（`--mmproj`）**【引擎级真机实测；镜像内复核占位待补充】

```bash
# docker run 包装同方式 1（镜像/挂载不变，模型换为带 mmproj 的组合），容器内命令：
llama-server \
  -m /models/Qwen3.5-2B-BF16.gguf \
  --mmproj /models/mmproj-BF16.gguf \
  -ngl 99 \
  --host 0.0.0.0 \
  --port 8080
```

   - 图像请求经 OpenAI 接口 `image_url`（data-URI）传入；引擎侧多模态面已真机
     验证（图像问答正确）。

4. **MTP 自投机解码服务（`--spec-type draft-mtp`）**【引擎级真机实测（解码 +24%~33%）；镜像内复核占位待补充】

```bash
# docker run 包装同方式 1，容器内命令：
llama-server \
  -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
  --spec-type draft-mtp \
  -c 8192 \
  -ngl 99 \
  --host 0.0.0.0 \
  --port 8080
```

   - GGUF 内嵌 MTP 张量（`blk.*.nextn.*`）时自动启用自投机（无需独立 draft
     文件）；须显式 `-c`/`--ctx-size`（MTP 使 KV 翻倍，默认 ctx 会装载失败）。

5. **多卡 tensor split 服务（`--tensor-split`）**【引擎级真机实测（AllReduce 跑在
   HCCL 上）；镜像内复核占位待补充】

```bash
# 双卡机：docker run 增加 --device /dev/dri/renderD129，容器内命令：
llama-server \
  -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
  -ngl 99 \
  --tensor-split 1,1 \
  --host 0.0.0.0 \
  --port 8080
```

   - 多卡 AllReduce 经 HCCL；`--split-mode row` 不可用（VMM 编译排除）。

6. **单轮/脚本化生成（llama-cli）**【引擎级真机实测；镜像内复核占位待补充】

```bash
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-cli \
  -m /models/Qwen3.5-2B-Q4_K_M.gguf \
  -st \
  -p "用一句话介绍你自己" \
  -n 128 \
  -ngl 99
```

   - `-st`/`--single-turn` 用于脚本化单轮生成。

7. **性能基准（llama-bench）**【镜像内实测】——命令与输出见 §5。

8. **模型量化（llama-quantize）**【引擎级真机实测（Q4_K_M 管线）；镜像内复核占位待补充】

```bash
docker run --rm \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-quantize \
  /models/<model>-f16.gguf \
  /models/<model>-Q4_K_M.gguf \
  Q4_K_M
```

9. **困惑度评测（llama-perplexity）**【二进制在镜像内（构建清单）；镜像内实测占位待补充】

```bash
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-perplexity \
  -m /models/<model>.gguf \
  -f /path/to/test-text.txt \
  -ngl 99
```

通用注意：

- `-m` 必须指向具体 `.gguf` 文件（目录不被扫描，分片命名
  `model-XXXXX-of-YYYYY.gguf` 例外）。
- 方式 3–6、8–9 的镜像内逐项复核：待真机恢复补核（占位待补充）。

## 5. 性能测试

测量条件：真机 Mars GPU 单卡（钉 GPU0）、容器内执行、C=1 单流、`-r 2` 两跑、
CUDA graphs ON（构建默认）、模型 Qwen4-35B-A3B-Q4_K_M.gguf、2026-12-30 实测、
gpu-run 队列窗口（rc=0）。

执行命令：

```bash
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  -v /path/to/models/Qwen4-35B-A3B-GGUF:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 \
  llama-bench \
  -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
  -ngl 99 \
  -p 1024 \
  -n 1024 \
  -r 2
```

终端输出（GPU 型号按仓库红线泛称化；启动初期共享机争用的队列创建重试日志行
已剔除，运行以 rc=0 结束）：

```text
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

## 6. 注意事项

- 已知限制：FA 仅 f16×f16 KV 组合；`token_embd`（q6_K）回退 CPU（host 缓冲限制）；
  VMM 编译排除 → `--split-mode row` 不可用（多卡走 tensor-split，HCCL 已启用）；
  不含 test-backend-ops（算子级验证请用 ggml-mars 同源测试或自行构树）。
- 停服务：`ss -ltnp` 找 PID 精确 kill（禁 `pkill -f` 模式匹配，会误杀 ssh 会话）；
  测毕 `ht-smi` 复核 GPU 无残留进程（共享真机：排队不抢卡、一卡一任务）。
- 卸载：`docker rmi <image>` 即可（镜像自足，宿主机无残留）。
- 无特殊门控；环境变量已由镜像内置（见 §3）；容器内仅用户态驱动，宿主机须已装
  配套 Mars 内核驱动。
- 二进制 RPATH 兼容：镜像内 `/opt/hpcc-3.10.2` 软链已内置（指向 `/opt/hpcc`），
  自带库经 `LD_LIBRARY_PATH=/opt/llama` 解析，无需额外设置。
