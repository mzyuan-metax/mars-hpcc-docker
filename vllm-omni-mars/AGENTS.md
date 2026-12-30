# AGENTS.md — vllm-omni-mars 镜像构建细则

> 通用流程/物料/推送见根 `AGENTS.md`；vllm-mars 本体的构建细则见
> `../vllm-mars/AGENTS.md`。本文件只记录 omni 镜像特有事项。

## 1. 构建决策记录

- **基础镜像 = vllm-mars 镜像本体**（用户要求 + 技术必然）：omni 插件与 host
  vllm/vllm_mars 时代强绑定（0.32 omni 在 0.35 host 上 import 即失败，实证
  见 VLLM_OMNI_PROBE_REPORT）。构建机默认用本地别名 `vllm-mars:dev-<os>-<arch>`
  （vllm-mars build.sh 同一次产出），也可 `BASE_IMAGE=<ACR全名>` 指向已推送镜像。
- **闭包增量 = 真机 omni035 venv 的精确差集**：`requirements-omni.txt`（132 pin）
  由 `tools/gen_requirements_omni.py` 在构建机生成——对比 omni035-venv
  `pip list --format=freeze` 与 vllm-mars 镜像 requirements（含版本变化检测，
  如 huggingface_hub 2.7.0→2.8.0），排除 pip/setuptools/wheel 与 omni 核心双件。
  **不要手工增删 pin**；venv 重建后重跑生成脚本。
- **omni 核心双件单独 pin 在 Dockerfile**（不进 requirements-omni.txt）：
  `vllm_omni==0.35.0rc1+hpcc3.10.2.6.torch2.13.0` +
  `vllm_omni_mars==0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0`。
  **必须用含缓存 patch 的最终版**（g1b0ec5b = v0.35.0-dev 分支 HEAD，
  2026-12-19 封版；旧 release 资产 g987d06c/gad6901e 跑 diffusion 必崩）。
- **wheel 收集**：`tools/resolve_omni_wheels.py`（构建机运行）从
  omni035-wheelhouse{,/closure}、fa-offline、vllm-build/{dist,eco-wheels}、
  hcoplib-src/dist 按 (归一化名, 精确版本) 匹配收集到
  `~/mars-hpcc-docker-materials/omni-wheels/`；build.sh 启动时做齐套检查。
  vllm_omni_mars 最终 wheel 在 VLLM-omni-mars 仓库 Release（或工作区
  omni-release/），需先放入收集源目录。
- **USE_HUB_KERNELS=NO 必设**：transformers 5.x 的 hub-kernel 离线拉取在
  mars 上崩溃（vllm-omni-mars README 已知坑）。

## 2. 本镜像踩坑记录

1. **基础镜像 tag 联动**：omni 的 FW_TAG 必须与所用 vllm-mars 基础镜像完全
   一致（同 VLLM_MARS_FULL 默认值推导）。若基础镜像用了覆盖版本
   （`VLLM_MARS_FULL=` 改了），omni 构建必须传同样的值，否则 tag 前缀漂移。
2. **BuildKit 相对路径**：与 vllm-mars 同理——omni-wheels 由 build.sh rsync
   进 `omni-wheels-stage/`（上下文相对），bind mount 不用绝对路径。
3. **numpy 升级副作用**：闭包增量含 numpy==2.5.5（venv 实证版本），会覆盖
   conda 环境自带 numpy——torch 2.13 与 numpy 2.x 兼容（venv 即如此），勿回退。

## 3. 组件版本矩阵（0.35 线，2026-12-19）

| 组件 | 版本 | 备注 |
|------|------|------|
| 基础 | vllm-mars 0.35 线镜像 | 同机同次构建产出 |
| vllm_omni | 0.35.0rc1+hpcc3.10.2.6.torch2.13.0 | py3-none-any |
| vllm_omni_mars | 0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0 | 含缓存 patch（最终版） |
| 闭包增量 | 132 pin | requirements-omni.txt（venv 差集） |
| huggingface_hub | 2.8.0（自 2.7.0 升级） | 闭包增量内 |
| transformers | 5.25.1（不变） | 与基础镜像一致 |

## 4. 发布记录

| 日期 | tag | 构建结果 | 验证 | 推送 |
|------|-----|----------|------|------|
| 2026-12-19 | `...RC192304`（作废） | ⚠️ 基础镜像缺 build-essential（继承自旧 vllm-mars） | 未单独测（基础问题在 vllm-mars 层修复） | 未推送，镜像已删 |
| 2026-12-20 | `0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027` | ✅ 构建成功（基 vllm-mars RC200022 + omni 层） | ✅ 构建时验证（vllm_omni 0.35.0rc1 / vllm_omni_mars 0.35.0+g1b0ec5b / hub 2.8.0 / omni_plugins=['mars']）；✅ 容器探针（HtsmlHpccPlatform + 2×Mars GPU + torchcodec）；diffusion e2e 见下 | ✅ **已发布 ACR**（digest sha256:73d8965b...，16 层，2026-12-20 02:05） |

## 5. 容器探针结果（2026-12-19）

`docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129
--shm-size=16g vllm-omni-mars:dev-... python -c "..."` 结果：

- torch cuda_available=True, device_count=2；
- `import vllm_omni` / `import vllm_omni_mars` 均 OK（vllm_omni 有一条
  `past_key_values` docstring 契约警告 = qwen3_tts 模型文件已知噪音，非致命）；
- 平台探测：`HtsmlHpccPlatform`（带卡容器内）；
- HPCC 兼容性：`3.10.2 >= 3.8.2` 通过；
- entry-points：`vllm_omni.platform_plugins = ['mars']`；
- 版本：vllm_omni 0.35.0rc1+hpcc3.10.2.6.torch2.13.0、
  vllm_omni_mars 0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0、huggingface_hub 2.8.0。
