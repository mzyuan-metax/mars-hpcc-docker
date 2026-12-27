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
  带设备节点的容器内执行（`--device /dev/htcd --device /dev/dri/renderD*`，
  见 README 门禁与踩坑 6）。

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
6. **容器 GPU 直通 ≠ `--gpus all`**：构建机 docker 无 GPU runtime（仅 runc），
   `--gpus all` 无效；Mars GPU 需显式传设备节点：`--device /dev/htcd`
   （驱动控制，major 507）+ `--device /dev/dri/renderD128[129]`（每卡 DRM
   渲染节点，major 226）+ `--shm-size=16g`（mars torch 用 /dev/shm 快照，
   默认 64MB 不够）。只传 /dev/htcd 会报 "CUDA driver initialization
   failed"。设备清单确认法：`ls /dev/htcd* /dev/dri/` 或捕获宿主机 GPU
   进程 fd（`ls -l /proc/<pid>/fd | grep /dev/`，实测 = htcd + renderD128/129）。
7. **RC tag 时区**：构建机时钟为 UTC——build.sh 的 RC 必须
   `TZ=Asia/Shanghai date +%d%H%M`（北京时间日时分），否则 RC 偏 8 小时。
8. **BuildKit 导出耗时**：全新增量层（SDK 6GB + torch/vllm ~15GB）导出+解包
   约 30-40 分钟（`#16 exporting/unpacking`），属正常，勿误判卡死；
   磁盘监控 `df /mnt/data2`（docker data-root）持续增长即在推进。
9. **vllm CLI 需要 GPU 设备节点**：无设备时 `vllm --help` 也会在平台探测期
   调 pyhtsml 查设备 ISA 版本而抛 `NVMLError_NotFound`（RC≠0）。带
   `--device /dev/htcd --device /dev/dri/renderD*` 即正常（RC=0）。
10. **媒体扩展依赖链（已全部修复，留档）**：`torchcodec`（视频输入）与
    `torchvision.io`（图像 IO）在裸 ubuntu 底座上缺一串系统库，逐个补齐：
    - `libjpeg-turbo8` + `libpng16-16` → torchvision.io；
    - `libxcb1` + `libfreetype6` → libtorchcodec_core4（SDK ffmpeg 为 4.x，
      libavcodec.so.58；torchcodec 依次探测 core7/6/5/4，命中 core4 后还差
      libxcb.so.1/libfreetype.so.6——宿主机系统自带所以真机 venv 从未暴露
      此缺口，**容器化才显现**；教训：宿主机验证过的栈 ≠ 容器内完整，
      媒体/IO 类扩展要在容器内用 `ldd | grep "not found"` 全量扫）；
    - ENV 补 `/opt/hpcc/ffmpeg/lib:/opt/hpcc/ffmpeg/thirdparty/lib`。
    修复后容器内 `import torchcodec.decoders` / `torchvision.io.image` 均 OK。
    PIL（自带 libjpeg）/imageio 路径不依赖上述库。
11. **镜像内必须有 C 编译器（build-essential）——致命**：triton-mars 运行时
    JIT 编译 host C 模块（`triton/backends/mars/driver.py` 的 `HpccUtils`，
    vllm mars 内核路径必经），无编译器 → EngineCore 初始化失败（进程内运行
    报 `Failed to find C compiler`；spawn 的 EngineCore 直接段错误
    `fail to create device last error buffer`）。官方 HPCC install.sh 装
    `build-essential` 同理。**对照实证**：旧 ubuntu24.04 镜像（metax 底座带
    gcc 13.3）容器内 Qwen3.5-4B TP=1 生成 e2e PASS；无 gcc 的新镜像同用例
    段错误。修复：`debs-toolchain/`（gcc/g++/make/libc6-dev +
    libjpeg-turbo8/libpng16-16，37 deb/61MB）作为独立层加在 vllm 闭包层之后
    （保持前层缓存稳定），并同步补 ENV 的 ffmpeg 库路径（torchcodec）。
    ⚠️ 不用 `build-essential` 元包而用 gcc/g++/make/libc6-dev 直装：
    build-essential → dpkg-dev → libdpkg-perl → perl 链会拉入 perl
    5.34.0-3ubuntu1.13，其 `perl-base (= 1.13)` 精确版本依赖与基础镜像
    自带 perl-base 1.11 冲突（dpkg 拒绝配置）。编译器场景用不到 dpkg-dev；
    若将来确需 build-essential，须同时带入与基础镜像 perl-base 同版本的
    perl，或先升级基础镜像内的 perl-base。
    ⚠️ 凡对基础镜像已有包有**精确版本依赖**（`= x.y`）的 deb，必须取与
    基础镜像完全一致的版本（libc6-dev 的 `libc6 (= ...)` 本次恰好匹配；
    不匹配时同样会拒绝配置）。抓取后跑一致性校验 + 在真实基础镜像上
    dpkg 试装（pretest）再定稿。
12. **e2e 脚本必须带 `if __name__ == "__main__":` 守卫**：vllm V1 用 spawn
    启动 EngineCore，子进程 re-import 主模块；无守卫 → 子进程重入 LLM()
    → 宿主 RuntimeError（bootstrap）/容器内嵌套初始化崩溃。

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
| 2026-12-19 | `0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC192249` | ✅ 构建成功（31.4GB 磁盘/10.8GB 内容） | ✅ 构建时验证（torch/vllm/vllm_mars/hcoplib + platform_plugins=['mars']）；✅ GPU 冒烟（2×X201 + matmul）；✅ CLI RC=0（带卡）；✅ 平台探测 HtsmlHpccPlatform；生成 e2e 见下 | 推送中 |
| 2026-12-19 | `...RC192249`（作废） | ⚠️ 缺 build-essential → 容器内 vllm 引擎初始化失败（triton JIT 无 C 编译器） | ❌ 生成 e2e 段错误（对照：旧 ubuntu24.04 镜像带 gcc → e2e PASS，定位见踩坑 11） | 已停止推送，镜像待删 |
| 2026-12-20 | `0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200022` | ✅ 构建成功（debs-toolchain 44 deb：gcc/g++/make/libc6-dev + libjpeg/libpng/libxcb1/libfreetype6） | ✅ 构建时验证；✅ GPU 冒烟；✅ 生成 e2e GEN_E2E_OK（Qwen3.5-4B TP=1）；✅ TORCHCODEC_OK + TORCHVISION_IO_OK | ✅ **已推送 ACR**（digest sha256:6201b998...，13 层，2026-12-20 01:07） |
| 2026-12-27 | `0.36.be83db9.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC270015` | ✅ 构建成功。**0.36 起 Dockerfile 移至 vLLM-mars 仓 v0.36.0-dev 分支 mars/docker/**（本目录仍为 0.35 线定义 + deb 工具包来源，DOCKER_KIT 同步）；vllm_mars wheel 用分支 tip 重建版 2aa5b1c0（Release 附件 b9bb6398 缺 hcHostAlloc_v0 映射已隔离并于 2026-12-27 替换为重建版（GitHub/Gitee 双端，sha256 回读一致）） | ✅ 构建时验证 + GPU 冒烟 + Qwen3.8-27B tp1（bench 24/25 \|Δ\|≤5% + gen_e2e OK）+ Qwen4-35B-A3B tp2（深预热定界 PASS）——详见分支 mars/docker/AGENTS.md §4 | ✅ **已推送 ACR**（digest sha256:8dbddecb...，2026-12-27 14:17） |
| 2026-12-20 | `...RC200006`（中间版，作废） | ⚠️ 缺 libxcb1/libfreetype6 → torchcodec 视频输入不可用（LLM/图像生成不受影响） | e2e PASS 但媒体扩展不全 | 未推送 |
