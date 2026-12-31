# LLAMACPP-120-RC201015-README — llama.cpp-mars 1.2.0 线镜像（历史版本）

## 发布记录

| 项目 | 日期/内容 |
|------|-----------|
| 镜像构建 | 2026-12-20 |
| ACR 发布 | 2026-12-20 |
| 状态 | 历史版本（已被 RC282013 取代） |

## 1. 版本特性

- llama.cpp 1.2.0（上游 tag v1.2.0，基线 commit 7b923e60）→ Mars HTHPCC 移植：
  GGML_USE_HIP + GGML_USE_HPCC 双宏 vendor shim（9 文件/309 行），Qwen4-35B-A3B
  端到端验证通过。
- 首版干净 tag 镜像。更早的 notorch-nopy 占位 tag 已废弃（ACR 残留同镜像 tag，
  可经控制台删除）。
- 精简底座：ubuntu 22.04 + 系统工具 deb + Mars 驱动用户态 + HPCC SDK 运行库 +
  预编译二进制；无 conda/torch/编译器层（早于 2026-12-23 打包规范：无工具链层、
  无 WORKDIR /workspace 约定）。
- 含 test-backend-ops（该版验证项目之一；后续版本移除，验证改为推理 e2e）。
- 引擎能力（当时）：CUDA graphs 未默认启用；多卡 AllReduce 未启用 HCCL
  （两项均在后续版本落地）。

## 2. 拉取镜像

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015
```

- **digest**：`sha256:9726c8be14b30cdcc84a88fb4d5b782dcc5d5e636a7d5587f337c0cbec4e7834`
- VPC 内网拉取：`registry-vpc.cn-shanghai.aliyuncs.com` 同路径。
- 组件：HPCC SDK 3.10.2.6（全量安装）/ Mars 驱动 3.100.2（仅用户态 umd）/
  llama.cpp 1.2.0（commit 7b923e60）。

## 3. 启动容器

```bash
docker run -it --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015
```

镜像内置环境变量（无需手动设置）：

```text
HPCC_PATH=/opt/hpcc
PATH=/opt/llama:/opt/htdriver/bin:/opt/hpcc/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
LD_LIBRARY_PATH=/opt/llama:/opt/hpcc/lib:/opt/hpcc/htshmem/lib:/opt/hpcc/ompi/lib:/opt/hpcc/ucx/lib:/opt/htdriver/lib:/opt/hpcc/htgpu_llvm/lib
```

- 该版早于 WORKDIR /workspace 约定；llama 系列二进制在 `/opt/llama`（已入 PATH）。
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
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015 \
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

3. **算子级测试（test-backend-ops）**【镜像内实测（2/2 backends、28017 ops OK）】
   ——该版含 test-backend-ops（后续版本移除）：

```bash
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015 \
  test-backend-ops \
  -b HPCC0
```

   - `-b` 为单值参数（一次一个后端）；`-b HPCC0` 与 `-b CPU` 分别跑。

4. **单轮/脚本化生成（llama-cli）**【源码级核证；镜像内复核占位待补充】

```bash
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015 \
  llama-cli \
  -m /models/Qwen3.5-2B-Q4_K_M.gguf \
  -st \
  -p "用一句话介绍你自己" \
  -n 128 \
  -ngl 99
```

5. **性能基准（llama-bench）**【源码级核证；镜像内实测占位待补充】

```bash
docker run --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015 \
  llama-bench \
  -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
  -ngl 99 \
  -p 512 \
  -n 128
```

6. **模型量化（llama-quantize）**【引擎级真机实测（Q4_K_M 管线）；镜像内复核占位待补充】

```bash
docker run --rm \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015 \
  llama-quantize \
  /models/<model>-f16.gguf \
  /models/<model>-Q4_K_M.gguf \
  Q4_K_M
```

7. **多卡 tensor split 服务（`--tensor-split`）**【源码级核证；该版多卡 AllReduce
   走 internal 回退（HCCL 未启用），镜像内复核占位待补充】

```bash
# 双卡机：docker run 增加 --device /dev/dri/renderD129，容器内命令：
llama-server \
  -m /models/Qwen4-35B-A3B-Q4_K_M.gguf \
  -ngl 99 \
  --tensor-split 1,1 \
  --host 0.0.0.0 \
  --port 8080
```

8. **MTP 自投机解码服务（`--spec-type draft-mtp`）**【引擎级真机实测（v1.2.0
   引擎面，解码 +24%）；镜像内复核占位待补充】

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

   - GGUF 内嵌 MTP 张量（`blk.*.nextn.*`）时自动启用自投机；须显式 `-c`
     （MTP 使 KV 翻倍）。

通用注意：

- `-m` 必须指向具体 `.gguf` 文件（目录不被扫描，分片命名
  `model-XXXXX-of-YYYYY.gguf` 例外）。
- 多模态（`--mmproj`）、llama-perplexity 等：该版镜像内核证待真机恢复补核
  （占位待补充）。

## 5. 性能测试

历史版本，未存 1K-in/1K-out 实测数据。发布验证时的存量测试记录：

| 测试项目 | 结果 | 说明 |
|----------|------|------|
| Qwen3.5-2B-Q4_K_M 容器内单卡推理 | Prompt 340.1 t/s / Generation 82.3 t/s | pp512/tg128 测试 |
| test-backend-ops | 2/2 backends、28017 ops OK | 该版含 test-backend-ops |

1K-in/1K-out 正式数据见当前主力镜像 RC282013（`LLAMACPP-120-RC282013-README.md` §5）。

## 6. 注意事项

- 已知限制（当时）：FA 仅 f16×f16 KV 组合；`token_embd`（q6_K）回退 CPU；
  VMM 未启用 → `--split-mode row` 不可用；多卡 AllReduce 走 internal 回退
  （HCCL 未启用）。
- 停服务：`ss -ltnp` 找 PID 精确 kill（禁 `pkill -f` 模式匹配，会误杀 ssh 会话）；
  测毕 `ht-smi` 复核 GPU 无残留进程。
- 卸载：`docker rmi <image>` 即可（镜像自足，宿主机无残留）。
- 无特殊门控；环境变量已由镜像内置（见 §3）；容器内仅用户态驱动，宿主机须已装
  配套 Mars 内核驱动。
