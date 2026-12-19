#!/usr/bin/env bash
# =============================================================================
# 镜像推送辅助（工作机执行）：docker save 产物 tar → crane push 到 ACR
#
# 用法:
#   DOCKER_CONFIG=<ACR凭据目录> bash tools/crane_push_image.sh \
#       <image.tar> <registry/ns/framework:tag>
#
# 说明:
#   - 构建机（air-gapped）docker save 出 tar → rsync 回工作机 → 本脚本推送；
#   - crane 按 blob 去重：派生镜像（如 vllm-omni-mars 基于 vllm-mars）在基础
#     镜像推送后再推，只上传新增层；
#   - tag 必须不含 '+'（docker/OCI 语法，见根 README）；
#   - 大镜像推送用后台任务 + 日志轮询；完成后 `crane ls` 确认。
# =============================================================================
set -euo pipefail

TAR="${1:?用法: crane_push_image.sh <image.tar> <ref>}"
REF="${2:?用法: crane_push_image.sh <image.tar> <ref>}"
CRANE="${CRANE:-$(dirname "$0")/../bin/crane}"
[ -x "$CRANE" ] || CRANE=crane   # PATH 兜底

case "$REF" in
    *"+"*) echo "错误: tag 不允许 '+' 字符（见根 README 注意事项 1）" >&2; exit 1;;
esac

echo "[push] tar : $TAR ($(du -h "$TAR" | cut -f1))"
echo "[push] ref : $REF"
"$CRANE" push "$TAR" "$REF"
echo "[push] DONE: $REF"
echo "[push] 确认: crane ls $(dirname "$REF" | sed 's|.*/||' >/dev/null; echo "$REF" | cut -d: -f1) "