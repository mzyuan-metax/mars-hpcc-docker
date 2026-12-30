# AGENTS.md — mars-hpcc-docker 运维手册

> 供 Agent/运维人员执行镜像构建与发布。
> **安全红线**：本仓库会被推送/共享——严禁把构建机/发布机的 IP、账号、密码、
> token 写入本仓库任何文件。凭据只通过环境变量或本地未跟踪文件注入
> （如 `DOCKER_CONFIG` 指向本地 docker 配置目录）。

## 1. 环境拓扑

| 角色 | 说明 | 网络 |
|------|------|------|
| 工作机（本仓库所在） | 物料准备、git 仓库、crane 推送 ACR | 有外网（可达 Docker Hub / 阿里云镜像 / ACR） |
| 构建机（真机） | Mars GPU 真机，`docker build` 在此执行 | **air-gapped**（无任何外网，含 ACR 公网/VPC 均不可达） |
| ACR | `registry.cn-shanghai.aliyuncs.com/insi-tech` | 仅工作机可达 |

构建机连接方式（凭据经环境变量注入，勿写入仓库）：

```bash
export BH=<构建机地址> BU=<用户>          # ssh 直连
# 或本地已配置好的 ssh config / 密钥
```

### 镜像仓库与命名空间

| 项 | 值 |
|----|----|
| 镜像地址（公网） | `registry.cn-shanghai.aliyuncs.com` |
| 镜像地址（VPC 内网） | `registry-vpc.cn-shanghai.aliyuncs.com` |
| 命名空间 | `insi-tech` |

完整镜像地址 = `<镜像地址>/<命名空间>/<框架名>:<tag>`。推送流程与 crane 用法见 §5，
验证门禁见 §4，tag 命名规则见 §6「命名/发布」。

### 框架名称（仓库名）

`vllm-mars`、`vllm-omni-mars`、`sglang-mars`、`llamacpp-mars` 等。
命名规则：`<AI框架名>-mars`（Mars HTHPCC 栈移植版）。

### 仓库结构

```
mars-hpcc-docker/
├── README.md                  # 仓库入口（七节规范）
├── AGENTS.md                  # 本文件：运维手册（约束/条件/过程/踩坑/台账）
├── tools/                     # 辅助工具（离线 deb 抓取、requirements 生成、flashinfer 兼容层生成器等）
├── vllm-mars/                 # vLLM 推理镜像
├── vllm-omni-mars/            # 多模态 Omni 镜像（基于 vllm-mars 派生）
├── sglang-mars/               # SGLang 推理镜像
└── llamacpp-mars/             # llama.cpp 镜像（原生 C++ 栈）
```

每个镜像目录：`Dockerfile` + `build.sh` + `README.md`（镜像专属）+ `AGENTS.md`（镜像专属踩坑/发布台账）。

## 2. 物料清单（构建机侧）

所有大体积物料放在构建机本地目录（默认 `/mnt/data1/pkgs` 与
`~/mars-hpcc-docker-materials/`），构建时以 BuildKit bind mount 挂入，
**不进 git、不进 build context tar**。

> **物理位置（2026-12-20 迁移）**：工作物料目录物理落在数据盘
> `/mnt/data1/mars-hpcc-docker-materials/`（6TB 级），`~/mars-hpcc-docker-materials`
> 是指向它的软链。build.sh 的 `$HOME/mars-hpcc-docker-materials` 默认路径、
> 日常命令、`docker save` 输出均经软链自动落到 /mnt/data1，**无需改脚本**。
> 离线镜像 tar 也统一存此处。SDK/驱动安装包仍在 `/mnt/data1/pkgs/`。

| 物料 | 默认位置（构建机） | 用途 | 来源 |
|------|--------------------|------|------|
| 基础镜像离线包 | `~/mars-hpcc-docker-materials/ubuntu-22.04-amd64.tar` | `docker load` 后作 FROM | 工作机 `crane pull --platform linux/amd64 index.docker.io/library/ubuntu:22.04` |
| conda py3.12 环境 | `/mnt/data1/pkgs/<SDK版本>/.layerspec/conda-py312-x86_64.tar` | 镜像内 Python 3.12（官方 HPCC 发行） | HPCC SDK 配套包 |
| Mars GPU 驱动 | `/mnt/data1/pkgs/X201/mars-driver-<版本>-deb-x86_64.run` | 容器内用户态驱动（`-m umd`） | Mars 驱动发布包 |
| HPCC SDK | `/mnt/data1/pkgs/X201/hpcc-sdk-<版本>/`（含 `hthpcc-sdk-install.sh` + `deb/`） | 编译器+用户态驱动+工具链 | HPCC SDK 发布包 |
| 运行时 wheel 闭包 | `~/mars-hpcc-docker-materials/wheels/` | torch/triton/vllm/hcoplib 及全部运行依赖 | 各仓库 Release + 真机构建产物（见各镜像 README） |
| Omni wheel | `~/mars-hpcc-docker-materials/omni-wheels/` | vllm_omni + vllm_omni_mars + omni 闭包增量 | VLLM-omni-mars Release + 真机 wheelhouse |
| 离线系统 deb | 各镜像目录 `debs/`（随仓库） | curl/vim/wget + 运行库 | `tools/fetch_jammy_debs.py`（工作机联网抓取） |

物料校验：各镜像 `build.sh` 启动时逐项检查存在性，缺项即报错退出。

## 2.5 镜像打包规范（2026-12-23 更新）

> 用户 2026-12-23 更新的打包规范，适用于所有后续镜像制作（含重建）。

1. **工作目录 `/workspace`**：所有镜像 Dockerfile 设 `WORKDIR /workspace`，
   进入容器默认落在 `/workspace`（`docker run -it <镜像>` 直接得到工作 shell）。
2. **制作与同步分离（两步）**：镜像制作（构建 + 验证）完成即结束本步，镜像留在
   构建机 + 台账记「待同步」；**同步上传（save→传输→crane push→ACR）只在用户
   明确说「同步镜像」时执行**，制作完成不得自行推送。
3. **版本选择 = 框架性能最优配置 + 先同意后制作**：制作前先给出该框架性能最优的
   配置版本（引擎/分支/关键 flag + 实测依据）供用户确认；**用户同意后才开始制作**。
4. **基础包齐备（自动可编译环境）**：镜像须自带可编译环境（gcc/g++/make 工具链）
   + curl/vim/wget，并核查补齐其他常用基础包。**已知缺口**：llamacpp-mars 原为
   精简底座无工具链层——自本规范起补 `debs-toolchain`（与 vllm/sglang 同源）；
   其余镜像制作时按 `ldd`/运行需求核查缺包。

## 3. 通用构建流程（每个镜像目录同构）

```bash
# 工作机 → 构建机同步仓库（排除大物料）
rsync -a --delete mars-hpcc-docker/ <构建机>:~/mars-hpcc-docker/

# 构建机：基础镜像离线包入库（仅首次）
docker load -i ~/mars-hpcc-docker-materials/ubuntu-22.04-amd64.tar

# 构建机：进入镜像目录执行构建（物料路径可用环境变量覆盖）
cd ~/mars-hpcc-docker/vllm-mars
bash build.sh            # 产出 registry.cn-shanghai.aliyuncs.com/insi-tech/<框架>:<tag>
```

`build.sh` 约定：
- 组件版本、物料路径、OS/ARCH、tag 前缀全部环境变量可覆盖（默认值=当前发布线）；
- RC tag 自动生成：`RC$(date +%d%H%M)`（日时分）；也可 `RC_TAG=` 指定复建同一 tag；
- 构建日志落盘 `build-<时间戳>.log`（构建机侧，不入库）。

## 4. 验证门禁（构建后、打 tag 推送前）

构建机有真 GPU（Mars X201），验证必须在容器内带卡执行：

```bash
# 通用冒烟（GPU 可见性 + torch 计算）
# 注意：Mars 平台不用 --gpus（构建机 docker 无 GPU runtime），需显式设备节点：
#   /dev/htcd（驱动控制）+ /dev/dri/renderD*（每卡一个）+ --shm-size（≥8g）
# 每台宿主机用 `ls /dev/htcd* /dev/dri/` 确认节点清单（2×X201 = htcd + renderD128/129）
docker run --rm --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g <镜像> python -c "
import torch
assert torch.cuda.is_available(), 'no GPU'
x = torch.randn(256, 256, device='cuda')
print('GPU matmul ok:', float((x @ x).sum()))"

# 各镜像专属门禁见其 README（导入探针 / CLI / 生成 e2e）
```

判过标准（从严）：
1. 容器内 `torch.cuda.is_available()` 为 True 且 matmul 数值正常；
2. 框架导入探针全绿（版本与 tag 声明一致）；
3. 各镜像 README 列出的 e2e（LLM 生成 / 多模态生成）通过。

## 5. 推送流程（工作机执行）

构建机无外网 → 镜像经 `docker save` 回传工作机，由 crane 推送：

```bash
# 构建机导出（xz 压缩，~2-4x 缩小）
docker save <镜像>:<tag> | xz -T 0 > /path/to/image.tar.xz

# 回传工作机后推送（DOCKER_CONFIG 指向含 ACR 凭据的配置目录）
xz -dc image.tar.xz | ...   # crane 不接受 stdin，需落盘为 docker-archive tar
DOCKER_CONFIG=<凭据目录> crane push image.tar <registry>/<ns>/<框架>:<tag>
```

注意：
- crane 推送前确认 tag 字符合法（无 `+`，见 §6「命名/发布」规则 9）；
- ACR 凭据目录示例：`{"auths":{"registry.cn-shanghai.aliyuncs.com":{"auth":"<base64 user:pass>"}}}`；
- 推送大镜像耗时长（数十 GB 级），用 nohup/后台任务并轮询日志；
- 推送后用 `crane ls <registry>/<ns>/<框架>` 确认 tag 存在。
- **blob 按仓库隔离**：派生镜像（vllm-omni-mars）与基础镜像（vllm-mars）共享的
  layer 在不同仓库间**不会自动复用**——ACR 不支持跨仓库 blob mount（mount API
  返回 401，双 scope token 亦无效），派生镜像推送会重传全部共享层。实测带宽
  ~4MB/s，11GB 派生镜像约 45 分钟。推送顺序：先基础镜像，后派生镜像。
- 工作机上传带宽是推送瓶颈（实测 ~4MB/s 到上海 ACR）；6GB 单层约 24 分钟。
- **`crane push` 直接消费 `docker save` 的 tar，无需 `docker load`**（crane 无
  daemon：解析 tar 的 layer/manifest 直推 registry）。工作机无需运行 docker。
- **推完即释放（标准流程）**：`crane push` 成功后立即删除工作机
  `.docker-push/*.tar`（镜像本体保留在构建机 docker + /mnt/data1 物料目录），
  避免工作机（WSL）磁盘被大 tar 占用。

## 6. 已知坑与经验（持续记录）

### 构建
1. **ubuntu:22.04 基础镜像无 `libgomp1`**：mars torch 导入即需
   `libgomp.so.1`。离线 deb 集必须含 `libgomp1`（已入 `vllm-mars/debs/`）。
   新基础镜像/新组件先做"容器内导入冒烟"再定稿 Dockerfile。
2. **jammy 的 vim 依赖 libpython3.10**（vim 内置 python）：离线 deb 闭包会
   连带 python3.10 运行库，属正常，勿删。
3. **离线 deb 闭包工具**：`tools/fetch_jammy_debs.py`（工作机运行，阿里云源，
   自动解析 Depends/Pre-Depends 传递闭包、跳过基础镜像已有包）。抓取后必须做
   一致性校验（每个 deb 的依赖 ∈ 基础镜像 ∪ deb 集），并**剔除基础镜像已有包**
   （如 libc6/dpkg/tar——容器内升级 glibc/dpkg 有风险）。
4. **驱动只装用户态**：容器内 `htdriver-install.sh -m umd`（仅 htsmt 等用户态
   包）；内核驱动由宿主机提供，切勿在容器内装 `mars-linux`/dkms 包。
5. **SDK 安装**：`hthpcc-sdk-install.sh -f`（llvm+umd+tools 全用户态），装完写
   `/etc/ld.so.conf.d/hpcc.conf` + `ldconfig`。SDK deb 外部依赖仅
   `libnuma1`（htkw/htucx）与 `libssl1.1|libssl3`（htompi，jammy 用 libssl3，
   基础镜像已含）。
6. **BuildKit bind mount 用构建机绝对路径**（大物料不进 context）；`COPY` 仅用
   于小文件（debs/xcb-libs/requirements）。
7. **pip 全离线**：`--no-index --find-links <wheel目录> --no-deps`，依赖以
   requirements 文件精确 pin（真机 venv 验证过的闭包），禁止解析期联网。
8. **torch/triton 先装**（`--no-deps`），requirements 闭包随后（含其运行依赖
   sympy/networkx/jinja2/filelock/fsspec 等；已装同版本会被 pip 跳过）。

### 命名/发布

**镜像 tag 方案**：

```
[AI框架版本(含SDK版本)]-torch版本-python版本-镜像操作系统-操作系统架构-RC日时分
```

示例：`registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC192140`

| 字段 | 说明 | 示例 |
|------|------|------|
| AI框架版本(含SDK版本) | 框架版本 + git sha + HPCC SDK 版本 | `0.35.g17de166.hpcc3.10.2.6` |
| torch版本 | `torch<主.次>` | `torch2.13`、`torch2.10` |
| python版本 | `py<主><次>` | `py312`、`py310` |
| 镜像操作系统-操作系统架构 | 见下方合法组合 | `ubuntu22.04-amd64` |
| RC日时分 | `RC` + 日时分（DDHHMM），**非官方镜像标识** | `RC192140`（12月19日 21:40） |

操作系统-操作系统架构合法组合（示例，可扩展）：`ubuntu22.04-amd64`、`ubuntu24.04-amd64`、
`kylinv10-arm64`、`kylinv11-amd64`、`kylinv11-arm64`。

> **原生 C++ 框架（如 llama.cpp）省略 torch/python 字段**：不依赖即不声明，tag 为
> `[框架版本(含SDK)]-镜像操作系统-架构-RC日时分`（例 `1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015`）。

**硬性规则**：

9. **tag 禁 `+`**：wheel 本地版本 `+` → tag 中渲染为 `.`（Docker/OCI 语法）。原始 `+`
   形式仅用于 wheel/pip 版本，不得用于镜像 tag。
10. **AI 框架版本必须含 SDK 版本**（如 `hpcc3.10.2.6`）；框架 wheel 若无 SDK 版本标识，
    必须重新编译后才能发布镜像。
11. **镜像 tag 必须带 `RC日时分`**（`RC$(date +%d%H%M)`，例 `RC192140` = 12月19日 21:40），
    与官方发布镜像区别；同一框架同一天多次构建，RC 时分不同即不同 tag。
12. **派生镜像 tag 前缀与基础镜像一致**（框架版本/SDK/torch/python/OS/架构相同），
    仅框架名与 RC 时分不同。
13. **镜像内组件（torch/triton/hcoplib/vllm/vllm_mars/transformers 等）版本必须与 tag
    声明一致**；组件升级时同步升 tag，不得复用旧 tag。
14. **推送前必须通过各镜像目录 README 定义的验证门禁**（导入探针 + GPU 冒烟 + 生成 e2e，
    按镜像而定；见 §4）。

### 真机环境
15. 构建机磁盘：单镜像展开后 ~60GB（SDK 12GB + torch/vllm 层 ~19GB + 基础），
    构建前 `df` 确认 ≥150GB 可用；构建失败残留用 `docker system prune` 清理。
16. 构建机 docker data-root 在独立数据盘（`/mnt/data2/docker`），容量单独确认。
17. 长构建用 `nohup setsid ... &` detach + 日志轮询（ssh 会话断开不影响构建）。

## 7. 发布记录台账

| 日期 | 镜像 | tag | 组件版本摘要 | 验证 | 状态 |
|------|------|-----|--------------|------|------|
| 2026-12-19 | vllm-mars | ...RC192249（作废） | 缺 build-essential → triton JIT 失败 | ❌ e2e 段错误 | 镜像已删（见 vllm-mars/AGENTS.md 踩坑 11） |
| 2026-12-20 | vllm-mars | 0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022 | SDK 3.10.2.6 / 驱动 3.100.2 / torch 2.13.0+mars / vllm 0.35.0+empty / vllm_mars 0.35.0+g17de166 / hcoplib 0.4.17 / 工具链+媒体库 44 deb | ✅ 构建时验证 + GPU 冒烟 + CLI + 生成 e2e（Qwen3.5-4B TP=1）+ torchcodec/torchvision.io | ✅ **已发布 ACR**（digest sha256:6201b998...，13 层） |
| 2026-12-20 | vllm-omni-mars | 0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027 | 基 vllm-mars RC200022 + vllm_omni 0.35.0rc1 / vllm_omni_mars 0.35.0+g1b0ec5b + 闭包 132 pin | ✅ 构建时验证 + 容器探针（HtsmlHpccPlatform + omni_plugins=['mars'] + torchcodec） | ✅ **已发布 ACR**（digest sha256:73d8965b...，16 层） |
| 2026-12-20 | vllm-omni-mars（diffusion e2e） | 同上 RC200027 | MiniMax-H3-Image 容器内 t2i | ✅ **DIFF_E2E_OK**：/health 200（~2.3min 就绪）、t2i 1024×1024 PNG 3.1MB、生成 11.0s、png_magic 校验过 | 已发布 |
| 2026-12-20 | sglang-mars | 0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC201437 | SDK 3.10.2.6 / 驱动 3.100.2 / torch 2.13.0+mars / sglang 0.5.23+mars / sglang-kernel 0.4.4 / hcoplib 0.4.17 / transformers 5.19.0 / 闭包 142 pin / flashinfer 兼容层（39 模块 + 28 顶层符号 stub）/ cu-bridge nvcc shim / GDN stages=1 | ✅ 构建时验证 + 容器探针 + **生成 e2e 通过**（Qwen3.5-4B：/generate 连贯答案 1.6s + /v1/chat/completions "2" finish=stop）；修复链：flashinfer stub + GDN smem（stages=1）+ nvcc shim + warm reset + skip-warmup | ✅ **已发布 ACR**（digest sha256:ce518687...，2026-12-20 17:00） |
| 2026-12-20 | llamacpp-mars | 1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC201015 | SDK 3.10.2.6 / 驱动 3.100.2 / llama.cpp 1.2.0（CMake/cu-bridge 产物） | ✅ test-backend-ops 2/2 backends（28017 ops OK）；✅ Qwen3.5-2B-Q4_K_M 容器内推理（pp 340.1 / tg 82.3 t/s） | ✅ **已发布 ACR**（干净 tag，digest sha256:9726c8be...，2026-12-20 17:08；原生栈 tag 省略 torch/python 字段。旧 notorch-nopy tag 同镜像仍在 ACR，可经阿里云控制台删除） |
| 2026-12-21 | sglang-omni-mars | 1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950 | SDK 3.10.2.6 / 驱动 3.100.2 / torch 2.13.0+mars / **sglang 1.0.0+mars（时代匹配宿主）** / sglang-kernel 0.4.4 / hcoplib 0.4.17 / transformers 5.19.0 / 闭包 142 pin / flashinfer 兼容层（45 模块 stub）/ cu-bridge nvcc shim / GDN stages=1 / **sglang-omni 0.3.0 + 增量 22 wheel + pynvml-mars** / CC 强制关闭 ENV | ✅ 构建时 sanity + 非 GPU 探针全绿 + **基座 e2e 通过**（sglang 1.0.0 线首次真卡验证：/generate 连贯答案 47 tok + /v1/chat/completions "2" finish=stop）；omni 生成 e2e 待模型 | ✅ **已发布 ACR**（digest sha256:39bedc23...，2026-12-22 10:39） |
| 2026-12-22 | llamacpp-mars | 1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC221649 | SDK 3.10.2.6 / 驱动 3.100.2 / llama.cpp 1.2.0（**新二进制树 ~/llama.cpp-mars：VMM 内存池 + 多卡 NCCL→HCCL + CUDA graphs 默认开**；libatomic1 deb 修复；**不含 test-backend-ops**） | ✅ 构建时 sanity（llama-cli --version）+ **推理 e2e 通过**（Qwen3.5-2B-Q4_K_M 单卡：/health 200 + /v1/chat/completions 连贯回答 ~402 pp / ~88 tg t/s）；tbo 门禁按用户要求豁免 | ✅ **已发布 ACR**（digest sha256:27e2eb86...，2026-12-22 17:29） |
| 2026-12-23 | llamacpp-mars | 1.2.0.1.hpcc3.10.2.6-ubuntu22.04-amd64-RC231607 | SDK 3.10.2.6 / 驱动 3.100.2 / llama.cpp **1.2.0.1（v1.2.0.1 分支 / 引擎 b13494，性能最优：NCCL→HCCL 保留 + VMM 编译排除，tg128 110.74 +23%）**；**新打包规范合规**（WORKDIR /workspace + debs-toolchain 可编译环境 + 无 tbo） | ✅ 构建 sanity + WORKDIR/基础包/符号探针全绿 + **推理 e2e 通过**（Qwen3.5-2B 单卡：/health 200 + 连贯回答 首请求 ~101 tg t/s） | ⚠️ 被 RC282013 取代（llama.cpp-mars 版本线归一，1.2.0.1 前缀废弃；内容相同，不再同步） |
| 2026-12-28 | llamacpp-mars | 1.2.0.hpcc3.10.2.6-ubuntu22.04-amd64-RC282013 | SDK 3.10.2.6 / 驱动 3.100.2 / llama.cpp **v1.2.0 线（版本线归一后首个镜像，引擎 b13494，NCCL→HCCL 保留 + VMM 编译排除；内容与 RC231607 相同，tag 前缀 1.2.0.1→1.2.0）**；打包规范合规（WORKDIR /workspace + debs-toolchain + 无 tbo） | ✅ 构建 sanity + WORKDIR/工具链/符号探针（hccl=1/wcuMem=0）全绿 + **推理 e2e 通过**（Qwen3.5-2B-Q4_K_M 单卡：/health 200 + 连贯回答 finish=stop 49 tok，首请求 ~414 pp / ~107.7 tg t/s） | ✅ **已发布 ACR**（digest sha256:9eca077c...，2026-12-28 21:04，crane ls 核验在位） |
| 2026-12-27 | vllm-mars | 0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015 | SDK 3.10.2.6 / 驱动 3.100.2 / torch 2.13.0+mars / vllm 0.36.0（empty）/ vllm_mars 0.36.0+hpcc3.10.2.6.torch2.13.0（分支 tip 重建 wheel 2aa5b1c0）/ hcoplib 0.4.18+ge95d202 / eco 内核 13 件 + meteorjson / 闭包 141 pin / WORKDIR /workspace。**Dockerfile 随 vLLM-mars 仓 v0.36.0-dev 分支 mars/docker/ 维护**（deb 工具包仍复用本仓检出，DOCKER_KIT 同步） | ✅ 构建时验证 + 无卡探针 + GPU 冒烟 + **Qwen3.8-27B tp1**（bench 24/25 指标 \|Δ\|≤5% + gen_e2e OK）+ **Qwen4-35B-A3B tp2**（深预热定界 PASS：c1 ±1.3%/c8 ±4%/c16 -5.6%/c64 +15.8%/256x256 -0.8%，低并发偏差=首触伪影已定界） | ✅ **已推送 ACR**（digest sha256:8dbddecb...，2026-12-27 14:17）。⚠️ 镜像验证发现 0.36.0 Release 附件 wheel（b9bb6398）缺 hcHostAlloc_v0 映射（构建树 divergence），SDK 3.10.2.6 上 serve 插件加载即崩——**2026-12-27 附件已替换为重建版 2aa5b1c0**（GitHub asset 950727823 / Gitee 4386214，双端下载回读 sha256 一致） |
| 2026-12-29 | sglang-mars | 0.5.23.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC291935 | SDK 3.10.2.6 / 驱动 3.100.2 / torch 2.13.0+mars / sglang 0.5.23+mars（A3 配置：自动 prefill_shapes warmup 默认启用 + conv1d native 路由 + PR #9-#25 修复链全栈） | ✅ 镜像级门禁：基准门（镜像 C1 vs 源码稳态 ratio 1.00-1.01 PASS）+ ⑥ 15 点矩阵 CSV + 冒烟/导入/生成探针 + auto-warmup 实证 | ✅ **已发布 ACR**（digest sha256:95467ce4...）+ sglang-mars v0.5.23.1 tag/Release（wheel）+ Gitee |
| 2026-12-30 | sglang-mars | 1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC292102 | SDK 3.10.2.6 / 驱动 3.100.2 / torch 2.13.0+mars / sglang 1.0.0+mars（A3 配置同上；#22/#24/#26） | ✅ 镜像级门禁：基准门（ratio 0.99 PASS）+ ⑥ 15 点矩阵 CSV + 探针 | ✅ **已发布 ACR**（digest sha256:d224317e...）+ sglang-mars v1.0.0.1 tag/Release（wheel）+ Gitee |
