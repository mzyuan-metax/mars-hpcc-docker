# sglang-mars 镜像

Mars HTHPCC GPU（X201）上的 SGLang 推理镜像：sglang 1.0.0（Mars 移植线）+
sglang-kernel（纯 Python API 层，编译算子来自 hcoplib）+ pytorch-mars/triton-mars
+ HPCC SDK/驱动用户态，全部离线安装。

## 镜像全称（当前发布线：sglang 1.0.0）

```
registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC<DDHHMM>
```

> tag 字段说明：wheel 版本 `1.0.0+mars3.10.2.6` → 去 `.0` 补丁位、`+`→`.`
> （docker/OCI tag 非法字符）得 `1.0.mars3.10.2.6`。完整规则见根 README。

## 镜像分层（自底向上）

| 层 | 内容 | 版本 |
|----|------|------|
| 基础 | ubuntu:22.04（离线包 docker load） | 22.04 |
| 系统工具 | curl/vim/wget + 运行库（离线 deb）；apt→阿里云源、pip→清华源已配置 | — |
| Python | conda py3.12（HPCC 官方发行）→ /opt/conda | 3.12 |
| GPU 驱动 | Mars 驱动用户态（`htdriver-install.sh -m umd`）→ /opt/htdriver | 3.100.2 |
| SDK | HPCC SDK（htgpu_llvm + 用户态驱动 + 工具链）→ /opt/hpcc | 3.10.2.6 |
| 深度学习底座 | pytorch-mars + triton-mars（预编译 wheel） | torch 2.13.0+mars3.10.2.6 / triton 3.6.0+mars |
| 推理栈 | sglang + sglang-kernel + hcoplib + flashinfer + 运行依赖闭包（142 wheel） | sglang 1.0.0+mars3.10.2.6 / sglang-kernel 0.4.4 / hcoplib 0.4.17+gd534fe3 / transformers 5.19.0 |
| 工具链 | gcc/g++/make + 媒体库（triton-mars 运行时 JIT 必需 C 编译器） | — |

**与 vllm-mars 的关键差异**：sglang 1.0.0 线 pin **transformers 5.19.0**
（vllm-mars 0.35 线为 5.25.1）——两镜像的 transformers 版本互斥，因此
sglang-mars 是**独立底座镜像**（不基于 vllm-mars），也不含 vllm 栈。

组件 wheel 来源：

- `sglang-1.0.0+mars3.10.2.6`：sglang-mars 仓库 1.0.0 线真机构建产物
  （构建机 `~/sglang-mars-dist-1.0.0/`）；
- `sglang_kernel-0.4.4+mars3.10.2.6.torch2.13.0`：从真机已验证 sglang-venv
  重打包（`wheel pack`，与镜像内容逐字节一致）；
- `hcoplib`/`flashinfer`/`torch`/`triton`：与 vllm-mars 同源（各 `*-mars` 仓库
  Release / HPCC 配套 wheel）；
- 其余闭包：`requirements-sglang.txt` 精确 pin（真机 sglang-venv 验证过的
  142 包差集，`tools/` 脚本生成/收集）。

## 构建

```bash
# 构建机（air-gapped；物料见根 AGENTS.md §2 + 本目录 build.sh 头部说明）
cd sglang-mars
bash build.sh
# 产出: registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-mars:<tag>
#       + 本地别名 sglang-mars:dev-ubuntu22.04-amd64
```

骨架层（debs/conda/驱动/SDK/torch）与 vllm-mars Dockerfile 逐字一致——同机
构建时 BuildKit 可复用缓存层。常用覆盖变量：`BASE_IMAGE`、`OS_TAG`/`ARCH_TAG`、
`RC_TAG`、各组件版本、`WHEELS_DIR`/`SGLANG_WHEELS_DIR` 等物料路径。

## 运行

```bash
# GPU 冒烟
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g <镜像> python -c "
import torch; assert torch.cuda.is_available()
x = torch.randn(256,256,device='cuda'); print(float((x@x).sum()))"

# SGLang OpenAI 服务（挂载权重 + 卡）
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/model:/models/m -p 30000:30000 <镜像> \
  python -m sglang.launch_server --model-path /models/m --port 30000 --trust-remote-code
```

镜像内已设 `HF_HUB_OFFLINE=1`、`TRANSFORMERS_OFFLINE=1`（全离线）。

## 验证门禁（发布前必过）

1. **GPU 冒烟**：上方 `--gpus` 等价命令（设备节点版）torch matmul；
2. **导入 + 算子探针**：容器内 `import sglang`、`import sgl_kernel`，
   `torch.ops.sgl_kernel.*` 命名空间算子在位（hcoplib 提供）；
   版本与 tag 声明一致；
3. **triton 广度套件**：16/16，maxdiff=0（sglang-mars 移植期基线）；
4. **生成 e2e**：`/generate` 与 `/v1/chat/completions` 真卡输出连贯、
   确定性、稳定（小模型即可，如 Qwen3-0.6B/4B 级）。

## 已知限制

- 容器内仅用户态驱动；宿主机必须已装配套 Mars 内核驱动；
- 厂商 kernel 特性 flag（hcoplib/hctlassEx 融合路径）默认关闭（dormant），
  核心服务不依赖；启用需按 sglang-mars 移植报告逐项验证；
- sglang-kernel 为纯 Python API 层（算子全部来自 hcoplib），无独立编译产物。