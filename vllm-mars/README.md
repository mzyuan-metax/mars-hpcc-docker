# vllm-mars 镜像

Mars HTHPCC GPU（X201）上的 vLLM 推理镜像：host vLLM（empty 构建）+ vllm_mars
平台插件 + hcoplib 算子库 + pytorch-mars/triton-mars + HPCC SDK/驱动用户态，
全部离线安装，单镜像即可部署 LLM 推理服务。

## 镜像全称（当前发布线 0.35）

```
registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC<DDHHMM>
```

> tag 中 `+` 渲染为 `.`（docker/OCI tag 非法字符），对应 wheel 本地版本
> `0.35.0+g17de166.hpcc3.10.2.6.torch2.13.0`。完整规则见根 README。

## 镜像分层（自底向上）

| 层 | 内容 | 版本 |
|----|------|------|
| 基础 | ubuntu:22.04（离线包 docker load） | 22.04 |
| 系统工具 | curl/vim/wget + 运行库（离线 deb）；apt→阿里云源、pip→清华源已配置 | — |
| Python | conda py3.12（HPCC 官方发行）→ /opt/conda | 3.12 |
| GPU 驱动 | Mars 驱动用户态（`htdriver-install.sh -m umd`）→ /opt/htdriver | 3.100.2 |
| SDK | HPCC SDK（htgpu_llvm + 用户态驱动 + 工具链）→ /opt/hpcc | 3.10.2.6 |
| 深度学习底座 | pytorch-mars + triton-mars（预编译 wheel） | torch 2.13.0+mars3.10.2.6 / triton 3.6.0+mars |
| 推理栈 | host vllm（empty）+ vllm_mars 插件 + hcoplib + 运行依赖闭包（155 wheel） | vllm 0.35.0+empty / vllm_mars 0.35.0+g17de166 / hcoplib 0.4.17+gd534fe3 |

组件 wheel 来源（均已在真机验证，见根 AGENTS.md §2）：

- `torch`/`triton`/`flash_attn`/`flashinfer`/`mamba_ssm`/`apex` 等 mars 轮子：
  HPCC 3.10.2.6 配套 wheel 包 + 各 `*-mars` 仓库 Release；
- `vllm-0.35.0+empty`：vLLM-mars 仓库 0.35 线 host 空构建（cu-bridge empty 目标）；
- `vllm_mars-0.35.0+g17de166...`：vLLM-mars 仓库 v0.35.0-dev 分支真机编译产物；
- `hcoplib-0.4.17+gd534fe3...`：hcoplib 仓库 Release；
- 其余 ~140 个纯 Python/二进制依赖：`requirements-image.txt` 精确 pin
  （真机 venv 验证过的完整闭包）。

## 构建

```bash
# 构建机（air-gapped，需 Mars GPU 宿主机；物料见根 AGENTS.md §2）
cd vllm-mars
bash build.sh
# 产出: registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:<tag>
#       + 本地别名 vllm-mars:dev-ubuntu22.04-amd64
# 日志: build-<时间戳>.log / build-main.log
```

常用覆盖变量：`BASE_IMAGE`、`OS_TAG`/`ARCH_TAG`、`RC_TAG`、各组件版本、
`WHEELS_DIR`/`CONDA_TAR`/`DRIVER_RUN`/`SDK_DIR`（物料路径）、`SKIP_STAGE=1`
（已暂存物料时跳过 rsync）。

## 运行

> **GPU 直通（Mars 平台）**：容器内 GPU 需要三类设备节点 + 大共享内存：
> `/dev/htcd`（驱动控制）+ `/dev/dri/renderD*`（每卡一个渲染节点）+
> `--shm-size`（默认 64MB 不够）。本机（2×X201）示例：
> `--device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 --shm-size=16g`。
> 设备节点清单在每台宿主机上确认：`ls /dev/htcd* /dev/dri/`，或捕获宿主机
> GPU 进程打开的 fd（`ls -l /proc/<pid>/fd | grep /dev/`）。

```bash
# GPU 冒烟（设备节点按宿主机实际调整）
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g <镜像> python -c "
import torch; assert torch.cuda.is_available()
x = torch.randn(256,256,device='cuda'); print(float((x@x).sum()))"

# LLM 服务（挂载权重 + 卡）
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/Qwen4-35B-A3B:/models/qwen4 -p 8000:8000 <镜像> \
  vllm serve /models/qwen4 --served-model-name qwen4 \
  --tensor-parallel-size 2 --trust-remote-code --max-model-len 4096 \
  --gpu-memory-utilization 0.92 --enforce-eager --port 8000
```

镜像内已设 `HF_HUB_OFFLINE=1`、`TRANSFORMERS_OFFLINE=1`、
`VLLM_USE_RUST_FRONTEND=0`（全离线，无 Rust 前端）。

## 验证门禁（发布前必过）

1. **GPU 冒烟**：上方 `--gpus all` torch matmul（2×X201 任一卡）；
2. **导入探针**：`import torch/vllm/vllm_mars/hcoplib` 全绿，版本与 tag 一致，
   `vllm.platform_plugins` entry-point 含 `mars`；
3. **CLI**：容器内 `vllm --help`（或 `python -m vllm.entrypoints.cli main --help`）rc=0；
4. **生成 e2e**：小模型（如 Qwen3.5-4B / Qwen4-35B-A3B 短序列）单卡/双卡生成
   循环通过（参考 VLLM_MARS_E2E_TEST_REPORT 的口径）。

e2e 脚本：`gen_e2e.py`（本目录，Qwen3.5-4B 单卡示例）：

```bash
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/Qwen3.5-4B:/models/qwen35-4b:ro \
  -v $PWD/gen_e2e.py:/gen_e2e.py:ro <镜像> python /gen_e2e.py
# 判过：输出两条生成文本 + GEN_E2E_OK
```

⚠️ e2e 脚本必须带 `if __name__ == "__main__":` 守卫（vllm V1 spawn
EngineCore 会 re-import 主模块；无守卫 → 子进程重入 → 崩溃）。

## 已知限制

- 容器内仅用户态驱动；**宿主机必须已装 Mars 内核驱动**（版本配套，见驱动包说明）；
- SDK 含 htgpu_llvm 编译器（供 vllm 运行时 JIT 内核），镜像体积大（展开 ~60GB）；
- 全离线设计：模型权重需预先下载挂载，镜像内无任何联网下载路径。
