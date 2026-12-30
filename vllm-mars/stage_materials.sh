#!/usr/bin/env bash
# =============================================================================
# 物料暂存脚本（在构建机执行，build.sh 自动调用，也可单独跑）
#
# BuildKit 的 --mount=type=bind,source=... 相对构建上下文解析（不支持宿主机
# 绝对路径），因此大物料必须暂存进构建上下文。本脚本把规范位置的物料
# rsync 到本目录（materials/ 与 wheels/），幂等（未变化则跳过）。
#
# 规范物料位置（可用环境变量覆盖）:
#   CONDA_TAR   /mnt/data1/pkgs/<SDK>/.layerspec/conda-py312-x86_64.tar
#   DRIVER_RUN  /mnt/data1/pkgs/<GPU 型号子目录>/mars-driver-<ver>-deb-x86_64.run
#   SDK_DIR     /mnt/data1/pkgs/<GPU 型号子目录>/hpcc-sdk-<ver>/
#   WHEELS_DIR  ~/mars-hpcc-docker-materials/wheels/
# GPU 型号子目录默认自动探测（包含当前驱动包的子目录），可显式指定
# PKGS_SUBDIR（与 build.sh 同逻辑）。
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

HPCC_SDK_VERSION="${HPCC_SDK_VERSION:-3.10.2.6}"
MARS_DRIVER_VERSION="${MARS_DRIVER_VERSION:-3.100.2}"
MATERIALS_HOME="${MATERIALS_HOME:-$HOME/mars-hpcc-docker-materials}"
PKGS_ROOT="${PKGS_ROOT:-/mnt/data1/pkgs}"
CONDA_TAR="${CONDA_TAR:-${PKGS_ROOT}/${HPCC_SDK_VERSION}/.layerspec/conda-py312-x86_64.tar}"
if [ -z "${PKGS_SUBDIR:-}" ]; then
    for d in "$PKGS_ROOT"/*/; do
        if [ -e "${d}mars-driver-${MARS_DRIVER_VERSION}-deb-x86_64.run" ]; then
            PKGS_SUBDIR="$(basename "$d")"
            break
        fi
    done
fi
if [ -z "${PKGS_SUBDIR:-}" ] && { [ -z "${DRIVER_RUN:-}" ] || [ -z "${SDK_DIR:-}" ]; }; then
    echo "[stage] 无法在 ${PKGS_ROOT} 下探测 GPU 型号子目录；请显式指定" >&2
    echo "        PKGS_SUBDIR，或给 DRIVER_RUN/SDK_DIR 全路径" >&2
    exit 1
fi
DRIVER_RUN="${DRIVER_RUN:-${PKGS_ROOT}/${PKGS_SUBDIR}/mars-driver-${MARS_DRIVER_VERSION}-deb-x86_64.run}"
SDK_DIR="${SDK_DIR:-${PKGS_ROOT}/${PKGS_SUBDIR}/hpcc-sdk-${HPCC_SDK_VERSION}}"
WHEELS_DIR="${WHEELS_DIR:-${MATERIALS_HOME}/wheels}"

mkdir -p materials

echo "[stage] conda  : $CONDA_TAR -> materials/conda-py312-x86_64.tar"
rsync -a "$CONDA_TAR" materials/conda-py312-x86_64.tar

echo "[stage] driver : $DRIVER_RUN -> materials/mars-driver.run"
rsync -a "$DRIVER_RUN" materials/mars-driver.run

echo "[stage] sdk    : $SDK_DIR -> materials/hpcc-sdk/  (首次约 6GB)"
rsync -a "$SDK_DIR/" materials/hpcc-sdk/

echo "[stage] wheels : $WHEELS_DIR -> wheels/  (首次约 5.7GB)"
rsync -a "$WHEELS_DIR/" wheels/

echo "[stage] DONE"
du -sh materials wheels 2>/dev/null
