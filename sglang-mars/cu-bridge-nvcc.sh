#!/bin/bash
# cu-bridge nvcc shim for sglang-kernel JIT on Mars (no NVIDIA nvcc exists).
#
# sglang-kernel JIT-compiles some kernels (sgl_kernel_jit_*) at runtime via
# the nvcc-compatible toolchain path (<CUDA_HOME>/bin/nvcc). On Mars the
# cu-bridge (installed with the HPCC SDK at /opt/hpcc/tools/cu-bridge)
# provides `cucc`: an nvcc-flag-compatible compiler that targets htcc.
# This shim exposes cucc as `nvcc` so sglang's JIT toolchain resolves a
# working device compiler. Same pattern as the offline-build cu-bridge
# setups (fa-cudir / vllm-build / llama-mars cuda-toolkit/bin/nvcc).
export HPCC_PATH="${HPCC_PATH:-/opt/hpcc}"
export CUCC_PATH="${CUCC_PATH:-/opt/hpcc/tools/cu-bridge}"
export HPCC_CLANG_PATH="${HPCC_CLANG_PATH:-/opt/hpcc/htgpu_llvm/bin}"
export CUDA_PATH="${CUDA_PATH:-/opt/hpcc/tools/cu-bridge}"
exec /opt/hpcc/tools/cu-bridge/bin/cucc "$@"