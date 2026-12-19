#!/usr/bin/env bash
# =============================================================================
# vllm-omni-mars 构建脚本（在离线构建机执行，需先构建好 vllm-mars 基础镜像）
#
# 用法:
#   bash build.sh                          # 基础镜像默认用 vllm-mars:dev-ubuntu22.04-amd64
#   BASE_IMAGE=registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:<tag> bash build.sh
#   RC_TAG=RC192150 bash build.sh          # 指定 RC tag
#
# 约定（根 README 注意事项 4）: omni 镜像 tag 前缀必须与 vllm-mars 基础镜像
# 一致（框架版本/SDK/torch/python/OS/架构），仅 RC 时分不同。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

# ----------------------------- 命名 -----------------------------------------
REGISTRY="${REGISTRY:-registry.cn-shanghai.aliyuncs.com}"
NAMESPACE="${NAMESPACE:-insi-tech}"
FRAMEWORK="${FRAMEWORK:-vllm-omni-mars}"

# ---------- 组件版本（必须与基础 vllm-mars 镜像同线，0.35） ------------------
TORCH_VERSION="${TORCH_VERSION:-2.13.0+mars3.10.2.6}"
VLLM_MARS_FULL="${VLLM_MARS_FULL:-0.35.0+g17de166.hpcc3.10.2.6.torch2.13.0}"
VLLM_OMNI_VERSION="${VLLM_OMNI_VERSION:-0.35.0rc1+hpcc3.10.2.6.torch2.13.0}"
VLLM_OMNI_MARS_VERSION="${VLLM_OMNI_MARS_VERSION:-0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0}"
PY_VERSION="${PY_VERSION:-py312}"
OS_TAG="${OS_TAG:-ubuntu22.04}"
ARCH_TAG="${ARCH_TAG:-amd64}"

# --------------------------- 基础镜像与物料 ----------------------------------
# 基础镜像 = 本次构建产出的 vllm-mars 镜像（本地 dev 别名或 ACR 全名）
BASE_IMAGE="${BASE_IMAGE:-vllm-mars:dev-${OS_TAG}-${ARCH_TAG}}"
MATERIALS_HOME="${MATERIALS_HOME:-$HOME/mars-hpcc-docker-materials}"
OMNI_WHEELS_DIR="${OMNI_WHEELS_DIR:-${MATERIALS_HOME}/omni-wheels}"

# --------------------------- 镜像 tag 生成 -----------------------------------
# 与 vllm-mars 同规则；'+' 渲染为 '.'（docker tag 非法字符）
FW_TAG="${VLLM_MARS_FULL%%.torch*}"
FW_TAG="$(sed -E 's/^([0-9]+\.[0-9]+)\.0\+/\1+/' <<<"$FW_TAG" | tr '+' '.')"
TORCH_TAG="torch$(cut -d. -f1,2 <<<"$TORCH_VERSION")"
# RC 日时分按北京时间（构建机可能为 UTC 时区，必须显式 TZ）
RC_TAG="${RC_TAG:-RC$(TZ=Asia/Shanghai date +%d%H%M)}"
TAG="${FW_TAG}-${TORCH_TAG}-${PY_VERSION}-${OS_TAG}-${ARCH_TAG}-${RC_TAG}"
IMAGE="${REGISTRY}/${NAMESPACE}/${FRAMEWORK}:${TAG}"

# --------------------------- 前置校验 ----------------------------------------
docker image inspect "$BASE_IMAGE" >/dev/null 2>&1 || {
    echo "[check] 基础镜像不存在: $BASE_IMAGE" >&2
    echo "        先构建 vllm-mars（或 BASE_IMAGE=<ACR全名> 覆盖）" >&2
    exit 1
}
echo "[check] 基础镜像 ok: $BASE_IMAGE"

[ -d "$OMNI_WHEELS_DIR" ] || { echo "[material] MISSING: $OMNI_WHEELS_DIR" >&2; exit 1; }

# --------------------- 暂存 omni wheel 进构建上下文 --------------------------
# BuildKit bind-mount source 相对上下文解析；omni wheel 先 rsync 进本目录。
STAGE_DIR="omni-wheels-stage"
mkdir -p "$STAGE_DIR"
rsync -a "$OMNI_WHEELS_DIR/" "$STAGE_DIR/"

# 齐套检查（omni 核心 + requirements 闭包）
missing=0
for pat in "vllm_omni-${VLLM_OMNI_VERSION}-py3" "vllm_omni_mars-${VLLM_OMNI_MARS_VERSION}-py3"; do
    if ! find "$STAGE_DIR" -maxdepth 1 -iname "${pat}*.whl" | grep -q .; then
        echo "[material] MISSING wheel: ${pat}*.whl" >&2
        missing=1
    fi
done
while IFS= read -r line; do
    [ -z "$line" ] && continue
    name="${line%%==*}"; ver="${line##*==}"
    nfile="${name//-/_}"
    if ! find "$STAGE_DIR" -maxdepth 1 -iname "${nfile}-${ver}-*.whl" | grep -q . && \
       ! find "$STAGE_DIR" -maxdepth 1 -iname "${name}-${ver}-*.whl" | grep -q .; then
        echo "[material] MISSING closure wheel: ${name}==${ver}" >&2
        missing=1
    fi
done < requirements-omni.txt
[ "$missing" -eq 0 ] || { echo "omni 闭包 wheel 不齐（用 tools/resolve_omni_wheels.py 在构建机收集）" >&2; exit 1; }

# --------------------------- 构建 --------------------------------------------
LOG="build-$(date +%Y%m%d-%H%M%S).log"
echo "[build] image  : ${IMAGE}"
echo "[build] base   : ${BASE_IMAGE}"
echo "[build] log    : ${LOG}"

docker build \
    --file Dockerfile \
    --progress=plain \
    --build-arg BASE_IMAGE="$BASE_IMAGE" \
    --build-arg VLLM_OMNI_VERSION="$VLLM_OMNI_VERSION" \
    --build-arg VLLM_OMNI_MARS_VERSION="$VLLM_OMNI_MARS_VERSION" \
    --build-arg OMNI_WHEELS_DIR="omni-wheels-stage" \
    --tag "$IMAGE" \
    --tag "${FRAMEWORK}:dev-${OS_TAG}-${ARCH_TAG}" \
    . 2>&1 | tee "$LOG"

echo
echo "[build] DONE: ${IMAGE}"
echo "[next ] 验证门禁见 README.md（GPU 冒烟 + omni 探针 + 生成 e2e），通过后按根 AGENTS.md §5 推送"
