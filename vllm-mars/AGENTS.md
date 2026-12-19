# AGENTS.md — vllm-mars 镜像构建细则

> 通用流程/物料/推送见根 `AGENTS.md`；命名规则见根 `README.md`。本文件只记录
> 本镜像特有的构建决策、踩坑与发布记录。

## 1. 构建决策记录

- **基础镜像选 ubuntu:22.04 而非 MetaX hpcc-pytorch 社区镜像**：社区镜像绑定
  cr.metax-tech.com 私有仓库（离线/公开环境不可达），且自带 torch 2.10 + SDK
  3.10.2.2 旧栈；从裸 ubuntu 起建可完全自主控制每一层版本，物料全部来自
  `/mnt/data1/pkgs` 官方发布包。
- **Python 3.12 用 conda 发行包**（`.layerspec/conda-py312-x86_64.tar`）而非
  apt/deadsnakes：jammy 官方源无 python3.12；conda 包是 HPCC 官方镜像同款
  （含 pip/numpy 及 torch 运行依赖、ninja），与官方 install.sh 口径一致。
- **驱动只装 `-m umd`**：容器内只需要用户态（htsmt 等）；内核驱动（mars-linux/
  dkms）由宿主机提供。误装内核包会因容器无内核源码树/模块签名而失败。
- **SDK 用 `hthpcc-sdk-install.sh -f` 全量装**（llvm+umd+tools）：vllm 运行时
  JIT 内核（marlin/fp8 量化等）需要 htgpu_llvm + cu-bridge；只装 umd 会在
  运行期 JIT 时失败。装完写 `/etc/ld.so.conf.d/hpcc.conf` + `ldconfig`。
- **torch/triton 先单独装**（`--no-deps`），再装 requirements 闭包：闭包文件
  含同版本 torch pin，pip 自动跳过，不产生重复安装；分层也更清晰
  （底座层 vs 推理栈层，依赖闭包变更时只重建上层）。
- **xcb-libs 单独 COPY**（6 个 .so）：torchcodec 视频解码的 loader 依赖，
  不在 wheel 闭包内（沿用 12-17 ubuntu24.04 线验证过的做法）。
- **构建时验证不含 GPU**：已实证 `import torch`/`import vllm` 在无卡容器内
  正常（cuda.is_available()=False 不抛错）；GPU 相关验证一律放构建后
  `docker run --gpus all`（见 README 门禁）。

## 2. 本镜像踩坑记录（按时间）

1. **`# syntax=docker/dockerfile:1` 离线必炸**：BuildKit 会去 Docker Hub 解析
   frontend 镜像（air-gapped 超时失败）。Docker 29 内置 frontend 已支持
   `RUN --mount`，**删除 syntax 行**即可。
2. **bind mount 绝对路径无效**：`--mount=type=bind,src=/abs/path` 报
   `failed to calculate checksum ... not found`——BuildKit 的 source 相对
   构建上下文解析。对策：`stage_materials.sh` 把大物料 rsync 进上下文
   （materials/ + wheels/，幂等增量），Dockerfile 用相对路径 ARG。
3. **ubuntu:22.04 缺 libgomp1**：mars torch 导入即需 libgomp.so.1。离线 deb
   集已含（`tools/fetch_jammy_debs.py` 抓取 + 一致性校验）。**新基础镜像必须先
   跑容器内导入冒烟**（pretest 模式：debs→驱动→SDK→conda→torch 全链一次跑通
   再定稿 Dockerfile）。
4. **jammy vim 依赖 libpython3.10**：deb 闭包连带 python3.10 运行库（~8MB），
   正常现象。
5. **pip 镜像源配置**：`/etc/pip.conf` 写清华源（用户要求）；apt 源 sed 成
   阿里云。两者仅是"配置好备用"，构建全程 `--no-index` 不依赖网络。

## 3. 组件版本矩阵（0.35 线，2026-12-19）

| 组件 | 版本 | 备注 |
|------|------|------|
| ubuntu | 22.04 | 离线包（crane pull amd64） |
| HPCC SDK | 3.10.2.6 | `/mnt/data1/pkgs/X201/hpcc-sdk-3.10.2.6` |
| Mars 驱动 | 3.100.2 | `mars-driver-3.100.2-deb-x86_64.run`（umd） |
| torch | 2.13.0+mars3.10.2.6 | cp312 linux_x86_64 |
| triton | 3.6.0+mars3.10.2.6torch2.13 | cp312 |
| vllm (host) | 0.35.0+empty | cu-bridge empty 目标构建 |
| vllm_mars | 0.35.0+g17de166.hpcc3.10.2.6.torch2.13.0 | v0.35.0-dev 分支 |
| hcoplib | 0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13 | abi3 |
| transformers | 5.25.1 | 0.35 线区间 >=5.16.1,<5.26.0 |
| tokenizers | 0.23.3 | — |
| huggingface_hub | 2.7.0 | omni 线升到 2.8.0（见 vllm-omni-mars） |
| 闭包 | 155 wheel | requirements-image.txt 精确 pin |

## 4. 发布记录

| 日期 | tag | 构建结果 | 验证 | 推送 |
|------|-----|----------|------|------|
| 2026-12-19 | （构建中，RC 待定） | 构建+构建时验证通过 | GPU 冒烟/e2e 待跑 | 待推送 |