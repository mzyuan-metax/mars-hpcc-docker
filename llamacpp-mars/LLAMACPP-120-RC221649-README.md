# LLAMACPP-120-RC221649-README — llama.cpp-mars 1.2.0 线镜像（历史版本）

> **历史版本**：本镜像已被 `LLAMACPP-120-RC282013-README.md`（当前主力）取代。
> 本文件按 2026-12-29 镜像文档规范（六节）补记；1K/1K 正式性能基准以主力镜像为准（§5）。

## 1. 版本特性

- llama.cpp 1.2.0 **新二进制树**重建（2026-12-22 发布）：VMM 内存池 + 多卡
  NCCL→HCCL（经 cu-bridge，AllReduce 跑在 HCCL 上）+ CUDA graphs 默认开启。
- libatomic1 deb 修复（新构建传递依赖 `libatomic.so.1`，llama-cli → libggml-cuda）。
- **不含 test-backend-ops**（按用户要求；该版起验证门禁改为仅推理 e2e）。
- 精简底座：ubuntu 22.04 + 系统工具 deb + Mars 驱动用户态 + HPCC SDK 运行库 +
  预编译二进制；无 conda/torch/编译器层（早于 2026-12-23 打包规范：无工具链层、
  无 WORKDIR /workspace 约定）。

## 2. 拉取镜像

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649
```

- **digest**：`sha256:27e2eb86c33b12990746b6bfc669433e017780aca03c39e4268d4eea8730a948`
- VPC 内网拉取：`registry-vpc.cn-shanghai.aliyuncs.com` 同路径。
- 组件：HPCC SDK 3.10.2.6（全量安装）/ Mars 驱动 3.100.2（仅用户态 umd）/
  llama.cpp 1.2.0（新二进制树：VMM 内存池 + 多卡 HCCL + graphs ON）。

## 3. 启动容器

```bash
docker run -it --rm \
  --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649
```

- 设备节点按宿主机实际清单核对（`ls /dev/htcd* /dev/dri/`）；单卡任务挂一个
  renderD 节点即可，双卡机两个都挂。
- 该版早于 WORKDIR /workspace 约定；llama 系列二进制在 `/opt/llama`（已入 PATH）。

## 4. 推理服务（以 Qwen4-35B-A3B 为例；换模型按同模式替换路径/flags）

```bash
docker run -d --name llamacpp \
  --device /dev/htcd --device /dev/dri/renderD128 \
  --shm-size=16g -p 8080:8080 \
  -v /path/to/models:/models:ro \
  registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649 \
  llama-server -m /models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q4_K_M.gguf \
    -ngl 99 --host 0.0.0.0 --port 8080
```

- 示例模型可换（任意 GGUF 量化）；`-m` 必须指向具体 `.gguf` 文件（目录不被扫描，
  分片命名 `model-XXXXX-of-YYYYY.gguf` 例外）。
- OpenAI 接口 `/v1/chat/completions`、健康检查 `/health`；thinking 模型要直接答案
  请求带 `"chat_template_kwargs": {"enable_thinking": false}`（否则输出落 reasoning 字段）。

## 5. 性能测试（C=1，1K-in/1K-out——历史版本未存数据）

历史版本，1K/1K 口径数据未存。存量参考（发布台账，非 1K/1K 口径）：
Qwen3.5-2B-Q4_K_M 容器内单卡（graphs ON）`/health` 200 + 连贯回答，首请求
prompt eval ~402 t/s / generation ~88 t/s（较 RC201015 的 340/82 相当或略好，
符合 graphs ON 预期）。1K/1K 正式基准以当前主力镜像 RC282013 为代表
（见 `LLAMACPP-120-RC282013-README.md` §5）。

## 6. 注意事项

- 已知限制：FA 仅 f16×f16 KV 组合；`token_embd`（q6_K）回退 CPU；不含
  test-backend-ops（算子级验证请用主力镜像同款引擎树或 ggml-mars 同源门禁）。
- 多卡：NCCL→HCCL 已启用（tensor-split 路线）；本树 VMM 内存池为构建特性，
  `--split-mode row` 可用性未在该版验证（不作承诺）。
- 停服务：`ss -ltnp` 找 PID 精确 kill（禁 `pkill -f` 模式匹配，会误杀 ssh 会话）；
  测毕 `ht-smi` 复核 GPU 无残留进程。
- 卸载：`docker rmi <image>` 即可（镜像自足，宿主机无残留）。
- 门控：无特殊门控；`HPCC_PATH`/`LD_LIBRARY_PATH`/PATH 已由镜像 ENV 内置。
  容器内仅用户态驱动，宿主机须已装配套 Mars 内核驱动。
