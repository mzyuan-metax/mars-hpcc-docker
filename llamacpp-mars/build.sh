#!/usr/bin/env bash
# =============================================================================
# llamacpp-mars 构建脚本（在离线构建机执行）
#
# 用法:
#   bash build.sh                     # 默认 llama.cpp 1.2.0 + ubuntu22.04/amd64
#   RC_TAG=RC201015 bash build.sh     # 指定 RC tag
#
# 物料（构建机规范位置，可用环境变量覆盖）:
#   driver/sdk : /mnt/data1/pkgs/...（同 vllm-mars）
#   llama 二进制: /home/test/llama-mars/build-cmake/bin/（mars/build_cmake.sh
#                 产物；含 llama-cli/server/bench/quantize/test-backend-ops +
#                 libggml*.so，~235MB）
#   debs       : 自动从 ../vllm-mars/ 暂存（gitignored）
#
# tag 说明: llama.cpp 为原生 C++ 栈（无 python/torch 依赖），tag 直接省略
# torch/python 字段（不用占位符；见 llamacpp-mars/AGENTS.md）。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

# ----------------------------- 命名 -----------------------------------------
REGISTRY="${REGISTRY:-registry.cn-shanghai.aliyuncs.com}"
NAMESPACE="${NAMESPACE:-insi-tech}"
FRAMEWORK="${FRAMEWORK:-llamacpp-mars}"

# --------------------------- 组件版本 ----------------------------------------
HPCC_SDK_VERSION="${HPCC_SDK_VERSION:-3.10.2.6}"
MARS_DRIVER_VERSION="${MARS_DRIVER_VERSION:-3.100.2}"
LLAMA_VERSION="${LLAMA_VERSION:-1.2.0}"
OS_TAG="${OS_TAG:-ubuntu22.04}"
ARCH_TAG="${ARCH_TAG:-amd64}"
BASE_IMAGE="${BASE_IMAGE:-ubuntu:22.04}"

# --------------------------- 物料路径（构建机） ------------------------------
MATERIALS_HOME="${MATERIALS_HOME:-$HOME/mars-hpcc-docker-materials}"
# 物料根目录（其下按 GPU 型号分子目录；型号目录名不在仓库内硬编码——红线泛称化。
# 默认自动探测物料文件；亦可直接以 DRIVER_RUN/SDK_DIR 环境变量指定覆盖）
PKGS_ROOT="${PKGS_ROOT:-/mnt/data1/pkgs}"
DRIVER_RUN="${DRIVER_RUN:-$(find "$PKGS_ROOT" -maxdepth 2 -name "mars-driver-${MARS_DRIVER_VERSION}-deb-x86_64.run" 2>/dev/null | head -1)}"
SDK_DIR="${SDK_DIR:-$(find "$PKGS_ROOT" -maxdepth 2 -type d -name "hpcc-sdk-${HPCC_SDK_VERSION}" 2>/dev/null | head -1)}"
LLAMA_BIN_DIR="${LLAMA_BIN_DIR:-$HOME/llama-mars/build-cmake/bin}"
LLAMA_REPO_DIR="${LLAMA_REPO_DIR:-$HOME/llama-mars}"

# --------------------------- 镜像 tag 生成 -----------------------------------
# 规则: [框架版本(含SDK)]-OS-ARCH-RCDDHHMM（'+' → '.'，RC 北京时间；
#       原生栈无 torch/python，省略这两个字段）
FW_TAG="$(tr '+' '.' <<<"${LLAMA_VERSION}.hpcc${HPCC_SDK_VERSION}")"
RC_TAG="${RC_TAG:-RC$(TZ=Asia/Shanghai date +%d%H%M)}"
TAG="${FW_TAG}-${OS_TAG}-${ARCH_TAG}-${RC_TAG}"
IMAGE="${REGISTRY}/${NAMESPACE}/${FRAMEWORK}:${TAG}"

# --------------------------- 物料校验 ----------------------------------------
missing=0
for item in "$DRIVER_RUN:mars-driver" "$SDK_DIR:hpcc-sdk" "$LLAMA_BIN_DIR:llama-bin"; do
    path="${item%%:*}"; name="${item##*:}"
    if [ ! -e "$path" ]; then
        echo "[material] MISSING ${name}: ${path}" >&2
        missing=1
    else
        echo "[material] ok ${name}: ${path}"
    fi
done
[ -x "$LLAMA_BIN_DIR/llama-cli" ] || { echo "[material] llama-cli not executable: $LLAMA_BIN_DIR/llama-cli" >&2; missing=1; }
[ "$missing" -eq 0 ] || { echo "物料缺失，终止构建（见根 AGENTS.md §2）" >&2; exit 1; }

# --------------------------- 暂存进构建上下文 --------------------------------
if [ ! -d debs ]; then
    cp -a ../vllm-mars/debs debs
    echo "[stage] debs copied from ../vllm-mars/debs"
fi
if [ ! -d debs-toolchain ]; then
    cp -a ../vllm-mars/debs-toolchain debs-toolchain
    echo "[stage] debs-toolchain copied from ../vllm-mars/debs-toolchain"
fi
mkdir -p materials llama-bin
echo "[stage] driver/sdk -> materials/ ..."
rsync -a "$DRIVER_RUN" materials/mars-driver.run
rsync -a "$SDK_DIR/" materials/hpcc-sdk/
echo "[stage] llama binaries -> llama-bin/ ..."
rsync -a "$LLAMA_BIN_DIR/" llama-bin/
# test-backend-ops 不纳入镜像（用户要求；且其多 -b 门禁为假门禁，见
# llama.cpp-mars AGENTS 验证说明）。bin 目录若含 tbo 一并剔除。
rm -f llama-bin/test-backend-ops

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
    --build-arg LLAMA_VERSION="$LLAMA_VERSION" \
    --build-arg DRIVER_RUN="materials/mars-driver.run" \
    --build-arg SDK_DIR="materials/hpcc-sdk" \
    --tag "$IMAGE" \
    --tag "${FRAMEWORK}:dev-${OS_TAG}-${ARCH_TAG}" \
    . 2>&1 | tee "$LOG"

echo
echo "[build] DONE: ${IMAGE}"
echo "[build] 本地别名: ${FRAMEWORK}:dev-${OS_TAG}-${ARCH_TAG}"
echo "[next ] 验证门禁见 README.md（GPU 冒烟 + test-backend-ops + 小模型对拍 + 目标模型 e2e），通过后按根 AGENTS.md §5 推送"
