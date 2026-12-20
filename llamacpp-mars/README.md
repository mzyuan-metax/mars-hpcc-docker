# llamacpp-mars 镜像

Mars HTHPCC GPU（X201）上的 llama.cpp 推理镜像（GGUF 模型，单卡/多卡）：
llama.cpp 1.2.0（GGML_USE_HIP + GGML_USE_HPCC 双宏 shim 移植，Qwen4-35B-A3B
端到端验证通过）预编译二进制 + Mars 驱动用户态 + HPCC SDK 运行库，全离线。

## 镜像全称（当前版本：llama.cpp 1.2.0）

```
registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC<DDHHMM>
```

> tag 字段说明：llama.cpp 为原生 C++ 栈（无 python/torch），torch/python 字段
> 原生 C++ 栈无 torch/python 依赖，tag 直接省略这两个字段（不用占位符）；
> 框架版本 = 上游版本 + SDK 版本
> （`1.2.0.hpcc3.10.2.6`）。完整规则见根 README。

## 镜像分层（自底向上）

| 层 | 内容 | 版本 |
|----|------|------|
| 基础 | ubuntu:22.04（离线包 docker load） | 22.04 |
| 系统工具 | curl/vim/wget + 运行库（离线 deb）；apt→阿里云源已配置 | — |
| GPU 驱动 | Mars 驱动用户态（`htdriver-install.sh -m umd`）→ /opt/htdriver | 3.100.2 |
| SDK | HPCC SDK 运行库 → /opt/hpcc（+ 兼容软链 `/opt/hpcc-3.10.2`，二进制 RPATH 用） | 3.10.2.6 |
| llama.cpp | 预编译二进制（llama-cli/server/bench/quantize/test-backend-ops + libggml*）→ /opt/llama | 1.2.0 |

**无 python/torch/编译器层**——原生 C++ 栈，镜像精简（~13GB，主要为 SDK 运行库）。

二进制来源：构建机 `~/llama-mars/build-cmake/bin/`（llama.cpp-mars 仓库
`mars/build_cmake.sh` 路径产物，cu-bridge 虚拟 CUDA 工具链 + CMake；
Qwen4-35B-A3B e2e 与 test-backend-ops 28015/28015 基线同源）。

## 构建

```bash
# 构建机（air-gapped）
cd llamacpp-mars
bash build.sh
# 产出: registry.cn-shanghai.aliyuncs.com/insi-tech/llamacpp-mars:<tag>
#       + 本地别名 llamacpp-mars:dev-ubuntu22.04-amd64
```

常用覆盖变量：`BASE_IMAGE`、`OS_TAG`/`ARCH_TAG`、`RC_TAG`、`LLAMA_VERSION`、
`LLAMA_BIN_DIR`/`DRIVER_RUN`/`SDK_DIR`（物料路径）。

## 运行

```bash
# GPU 冒烟 + 版本
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 <镜像> llama-cli --version

# OpenAI 服务（GGUF 模型；-m 必须指向具体 .gguf 文件，目录不扫描）
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/models:/models -p 8080:8080 <镜像> \
  llama-server -m /models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q4_K_M.gguf \
    -ngl 99 --host 0.0.0.0 --port 8080 -c 4096
# 健康检查 /health；OpenAI 接口 /v1/chat/completions
# thinking 模型（Qwen3.5/Qwen4）默认输出在 reasoning_content；
# 请求带 "chat_template_kwargs": {"enable_thinking": false} 得直接答案
```

## 验证门禁（发布前必过；2026-12-19 真机基线）

1. **test-backend-ops**：容器内 `test-backend-ops -b HPCC0 -b HPCC1 -b CPU`
   0 失败（基线 28015/28015；日志若多次运行拼接，核对单次数字）；
2. **小模型对拍**：Qwen3-0.6B Q4_K_M GPU vs CPU 贪心输出逐字节一致
   （对拍时 stderr 分离）；
3. **目标模型 e2e**：Qwen4-35B-A3B Q4_K_M `llama-cli -ngl 99` 输出合理 +
   `llama-bench` 记录（基线 pp512 1472.84 t/s、tg128 30.54 t/s）；
4. **设备日志核对**：`Mars X201, HPCC (CDNA3-compat 0x942), Wave Size: 64`、
   层全部 offload。

## 已知限制

- FA 仅 f16×f16 KV 组合；`token_embd`（q6_K）回退 CPU（HPCC_Host 缓冲限制）；
- 未启用 VMM/CUDA graphs/NCCL；
- 容器内仅用户态驱动；宿主机必须已装配套 Mars 内核驱动；
- 镜像不含模型——GGUF 权重需预先转换（`convert_hf_to_gguf.py` +
  `llama-quantize`，方法见 llama.cpp-mars 仓库 AGENTS.md）并挂载。
