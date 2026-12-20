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
# tag 说明: llama.cpp 为原生 C++ 栈（无 python/torch），tag 的 torch/python
# 字段以 notorch/nopy 占位，保持字段结构完整（见 llamacpp-mars/AGENTS.md）。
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
DRIVER_RUN="${DRIVER_RUN:-/mnt/data1/pkgs/X201/mars-driver-${MARS_DRIVER_VERSION}-deb-x86_64.run}"
SDK_DIR="${SDK_DIR:-/mnt/data1/pkgs/X201/hpcc-sdk-${HPCC_SDK_VERSION}}"
LLAMA_BIN_DIR="${LLAMA_BIN_DIR:-$HOME/llama-mars/build-cmake/bin}"
LLAMA_REPO_DIR="${LLAMA_REPO_DIR:-$HOME/llama-mars}"

# --------------------------- 镜像 tag 生成 -----------------------------------
# 规则: [框架版本(含SDK)]-notorch-nopy-OS-ARCH-RCDDHHMM（'+' → '.'，RC 北京时间）
FW_TAG="$(tr '+' '.' <<<"${LLAMA_VERSION}.hpcc${HPCC_SDK_VERSION}")"
RC_TAG="${RC_TAG:-RC$(TZ=Asia/Shanghai date +%d%H%M)}"
TAG="${FW_TAG}-notorch-nopy-${OS_TAG}-${ARCH_TAG}-${RC_TAG}"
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
mkdir -p materials llama-bin
echo "[stage] driver/sdk -> materials/ ..."
rsync -a "$DRIVER_RUN" materials/mars-driver.run
rsync -a "$SDK_DIR/" materials/hpcc-sdk/
echo "[stage] llama binaries -> llama-bin/ ..."
rsync -a "$LLAMA_BIN_DIR/" llama-bin/
# test-backend-ops 在仓库根（不在 build-cmake/bin），一并暂存
if [ -f "$LLAMA_REPO_DIR/test-backend-ops" ]; then
    cp -a "$LLAMA_REPO_DIR/test-backend-ops" llama-bin/
    echo "[stage] test-backend-ops copied from repo root"
fi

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
