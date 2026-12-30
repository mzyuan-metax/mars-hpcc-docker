#!/usr/bin/env bash
# =============================================================================
# sglang-omni-mars 构建脚本（在离线构建机执行）
#
# 用法:
#   bash build.sh                     # 默认 sglang 1.0.0 基座 + sglang-omni 0.3.0
#   RC_TAG=RC210000 bash build.sh     # 指定 RC tag
#
# 物料（构建机规范位置，可用环境变量覆盖）:
#   conda/driver/sdk : /mnt/data1/pkgs/...（同 vllm-mars）
#   wheels (torch 底座): ~/mars-hpcc-docker-materials/wheels/
#   sglang 闭包      : ~/mars-hpcc-docker-materials/sglang-wheels/（含 sglang
#                      1.0.0 + sglang-kernel wheel）
#   omni 增量        : ~/mars-hpcc-docker-materials/omni-sglang-wheels/
#                      （22 增量 wheel + pynvml-mars + sglang-omni；增量 =
#                      真机 sglang-venv 参考环境对 sglang-mars 基线闭包的差集）
#   debs/debs-toolchain: 自动从 ../vllm-mars/ 暂存（gitignored）
#
# 基线闭包 requirements 构建时由 ../sglang-mars/requirements-sglang.txt 生成
# （单一事实来源），两处覆盖：sglang pin -> ${SGLANG_FULL}（时代匹配：
# sglang-omni 0.3.0 线要求 sglang 1.0.0）、imageio-ffmpeg -> 0.5.1（omni pin）。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

# ----------------------------- 命名 -----------------------------------------
REGISTRY="${REGISTRY:-registry.cn-shanghai.aliyuncs.com}"
NAMESPACE="${NAMESPACE:-insi-tech}"
FRAMEWORK="${FRAMEWORK:-sglang-omni-mars}"

# ----------------------- 组件版本（sglang 1.0.0 基座 + omni 0.3.0） ----------
HPCC_SDK_VERSION="${HPCC_SDK_VERSION:-3.10.2.6}"
MARS_DRIVER_VERSION="${MARS_DRIVER_VERSION:-3.100.2}"
TORCH_VERSION="${TORCH_VERSION:-2.13.0+mars3.10.2.6}"
TRITON_VERSION="${TRITON_VERSION:-3.6.0+mars3.10.2.6torch2.13}"
SGLANG_FULL="${SGLANG_FULL:-1.0.0+mars3.10.2.6}"
SGLANG_KERNEL_VERSION="${SGLANG_KERNEL_VERSION:-0.4.4+mars3.10.2.6.torch2.13.0}"
HCOP_LIB_VERSION="${HCOP_LIB_VERSION:-0.4.17+gd534fe3.hpcc3.10.2.6.torch2.13}"
SGLANG_OMNI_FULL="${SGLANG_OMNI_FULL:-0.3.0+sglang.omni0.3.0.hpcc3.10.2.6}"
PY_VERSION="${PY_VERSION:-py312}"
OS_TAG="${OS_TAG:-ubuntu22.04}"
ARCH_TAG="${ARCH_TAG:-amd64}"
BASE_IMAGE="${BASE_IMAGE:-ubuntu:22.04}"

# --------------------------- 物料路径（构建机） ------------------------------
MATERIALS_HOME="${MATERIALS_HOME:-$HOME/mars-hpcc-docker-materials}"
CONDA_TAR="${CONDA_TAR:-/mnt/data1/pkgs/${HPCC_SDK_VERSION}/.layerspec/conda-py312-x86_64.tar}"
# 物料根目录（其下按 GPU 型号分子目录；型号目录名不在仓库内硬编码——红线泛称化。
# 默认自动探测物料文件；亦可直接以 DRIVER_RUN/SDK_DIR 环境变量指定覆盖）
PKGS_ROOT="${PKGS_ROOT:-/mnt/data1/pkgs}"
DRIVER_RUN="${DRIVER_RUN:-$(find "$PKGS_ROOT" -maxdepth 2 -name "mars-driver-${MARS_DRIVER_VERSION}-deb-x86_64.run" 2>/dev/null | head -1)}"
SDK_DIR="${SDK_DIR:-$(find "$PKGS_ROOT" -maxdepth 2 -type d -name "hpcc-sdk-${HPCC_SDK_VERSION}" 2>/dev/null | head -1)}"
WHEELS_DIR="${WHEELS_DIR:-${MATERIALS_HOME}/wheels}"
SGLANG_WHEELS_DIR="${SGLANG_WHEELS_DIR:-${MATERIALS_HOME}/sglang-wheels}"
OMNI_WHEELS_DIR="${OMNI_WHEELS_DIR:-${MATERIALS_HOME}/omni-sglang-wheels}"

# --------------------------- 镜像 tag 生成 -----------------------------------
# 派生镜像规则：tag 前缀与宿主基座一致（sglang 1.0.0 -> '1.0.mars3.10.2.6'，
# 去 .0 补丁位；'+' 为 docker/OCI 非法字符 → '.'；RC 按北京时间）
FW_TAG="$(sed -E 's/^([0-9]+\.[0-9]+)\.0\+/\1+/' <<<"$SGLANG_FULL" | tr '+' '.')"
TORCH_TAG="torch$(cut -d. -f1,2 <<<"$TORCH_VERSION")"
RC_TAG="${RC_TAG:-RC$(TZ=Asia/Shanghai date +%d%H%M)}"
TAG="${FW_TAG}-${TORCH_TAG}-${PY_VERSION}-${OS_TAG}-${ARCH_TAG}-${RC_TAG}"
IMAGE="${REGISTRY}/${NAMESPACE}/${FRAMEWORK}:${TAG}"

# --------------------------- 物料校验 ----------------------------------------
missing=0
for item in "$CONDA_TAR:conda-py312" "$DRIVER_RUN:mars-driver" "$SDK_DIR:hpcc-sdk" \
            "$WHEELS_DIR:torch-wheels" "$SGLANG_WHEELS_DIR:sglang-wheels" \
            "$OMNI_WHEELS_DIR:omni-wheels"; do
    path="${item%%:*}"; name="${item##*:}"
    if [ ! -e "$path" ]; then
        echo "[material] MISSING ${name}: ${path}" >&2
        missing=1
    else
        echo "[material] ok ${name}: ${path}"
    fi
done
[ "$missing" -eq 0 ] || { echo "物料缺失，终止构建（见根 AGENTS.md §2）" >&2; exit 1; }

# 关键 wheel 抽查（sglang 基座 + omni）
for pat in "sglang-${SGLANG_FULL}-py3" "sglang_kernel-${SGLANG_KERNEL_VERSION}-py3" "transformers-5.19.0"; do
    if ! find "$SGLANG_WHEELS_DIR" -maxdepth 1 -iname "${pat}*.whl" | grep -q .; then
        echo "[material] MISSING sglang wheel: ${pat}*.whl" >&2
        missing=1
    fi
done
for pat in "sglang_omni-${SGLANG_OMNI_FULL}-py3" "pynvml_mars-"; do
    if ! find "$OMNI_WHEELS_DIR" -maxdepth 1 -iname "${pat}*.whl" | grep -q .; then
        echo "[material] MISSING omni wheel: ${pat}*.whl" >&2
        missing=1
    fi
done
[ "$missing" -eq 0 ] || exit 1

# --------------------------- 暂存进构建上下文 --------------------------------
# debs / debs-toolchain 单一事实来源 = ../vllm-mars/（暂存副本 gitignored）
if [ ! -d debs ]; then
    cp -a ../vllm-mars/debs debs
    echo "[stage] debs copied from ../vllm-mars/debs"
fi
if [ ! -d debs-toolchain ]; then
    cp -a ../vllm-mars/debs-toolchain debs-toolchain
    echo "[stage] debs-toolchain copied from ../vllm-mars/debs-toolchain"
fi

# flashinfer mars-compat 生成器（单一事实来源 = ../tools/）
cp -a ../tools/make_flashinfer_mars_compat.py ./make_flashinfer_mars_compat.py
# cu-bridge nvcc shim（单一事实来源 = ../sglang-mars/）
cp -a ../sglang-mars/cu-bridge-nvcc.sh ./cu-bridge-nvcc.sh

# 基线闭包 requirements：单一事实来源 = ../sglang-mars/requirements-sglang.txt
# 一处覆盖：sglang pin -> ${SGLANG_FULL}（时代匹配）。
# 注意：imageio-ffmpeg 不在此覆盖（基线 wheelhouse 只有 0.8.2）——0.5.1 的
# 降级安装由 Dockerfile 步骤 7.6 的增量 requirements 完成（0.5.1 wheel 在
# omni 增量目录，requirements-omni-delta.txt 已 pin）。
sed -E \
    -e "s/^sglang==.*/sglang==${SGLANG_FULL}/" \
    ../sglang-mars/requirements-sglang.txt > requirements-omni-base.txt
grep -q "^sglang==${SGLANG_FULL}$" requirements-omni-base.txt || {
    echo "[stage] ERROR: sglang pin 覆盖失败" >&2; exit 1; }
echo "[stage] requirements-omni-base.txt generated (sglang==${SGLANG_FULL})"

mkdir -p materials wheels sglang-wheels-stage omni-wheels-stage
echo "[stage] conda/driver/sdk -> materials/ ..."
rsync -a "$CONDA_TAR" materials/conda-py312-x86_64.tar
rsync -a "$DRIVER_RUN" materials/mars-driver.run
rsync -a "$SDK_DIR/" materials/hpcc-sdk/
echo "[stage] torch wheels -> wheels/ ..."
rsync -a "$WHEELS_DIR/" wheels/
echo "[stage] sglang wheels -> sglang-wheels-stage/ ..."
rsync -a "$SGLANG_WHEELS_DIR/" sglang-wheels-stage/
echo "[stage] omni delta wheels -> omni-wheels-stage/ ..."
rsync -a "$OMNI_WHEELS_DIR/" omni-wheels-stage/

# --------------------------- 构建 --------------------------------------------
LOG="build-$(date +%Y%m%d-%H%M%S).log"
echo "[build] image  : ${IMAGE}"
echo "[build] base   : ${BASE_IMAGE}"
echo "[build] log    : ${LOG}"

docker build \
    --file Dockerfile \
    --progress=plain \
    --build-arg BASE_IMAGE="$BASE_IMAGE" \
    --build-arg HPCC_SDK_VERSION="$HPCC_SDK_VERSION" \
    --build-arg MARS_DRIVER_VERSION="$MARS_DRIVER_VERSION" \
    --build-arg TORCH_VERSION="$TORCH_VERSION" \
    --build-arg TRITON_VERSION="$TRITON_VERSION" \
    --build-arg SGLANG_VERSION="$SGLANG_FULL" \
    --build-arg SGLANG_KERNEL_VERSION="$SGLANG_KERNEL_VERSION" \
    --build-arg HCOP_LIB_VERSION="$HCOP_LIB_VERSION" \
    --build-arg SGLANG_OMNI_VERSION="$SGLANG_OMNI_FULL" \
    --build-arg CONDA_TAR="materials/conda-py312-x86_64.tar" \
    --build-arg DRIVER_RUN="materials/mars-driver.run" \
    --build-arg SDK_DIR="materials/hpcc-sdk" \
    --build-arg WHEELS_DIR="wheels" \
    --build-arg SGLANG_WHEELS_DIR="sglang-wheels-stage" \
    --build-arg OMNI_WHEELS_DIR="omni-wheels-stage" \
    --tag "$IMAGE" \
    --tag "${FRAMEWORK}:dev-${OS_TAG}-${ARCH_TAG}" \
    . 2>&1 | tee "$LOG"

echo
echo "[build] DONE: ${IMAGE}"
echo "[build] 本地别名: ${FRAMEWORK}:dev-${OS_TAG}-${ARCH_TAG}"
echo "[next ] 验证门禁见 README.md（GPU 冒烟 + sglang/sglang_omni 导入探针 + sgl-omni CLI 挂载），通过后按根 AGENTS.md §5 推送"