# SGLANG-OMNI-100-README — sglang-omni-mars 镜像（RC210950）

## 发布记录

| 项目 | 值 |
|------|------|
| 镜像 tag | `1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950` |
| 发布日期 | 2026-12-21 |
| ACR digest | `sha256:39bedc23…`（全量可经 `crane digest` 核验） |

构建细则见本目录 `README.md`。

## 1. 版本特性

- **镜像内容**：sglang-omni 0.3.0（omni/语音/TTS 多阶段运行时，`sgl-omni` CLI + `omni` serve backend 插件）+ 宿主 sglang 1.0.0+mars 基座（官方源码直移 + hpcc 适配集）。
- **SDK 版本要求**：HTHPCC SDK ≥ 3.8.2（最低兼容约束；镜像内组件为对应 SDK 用户态配套）。
- **验证门禁**：GPU 冒烟 / 导入探针（`import sglang`、`import sglang_omni`）/ CLI 挂载（`sgl-omni --help`）已过；**基座 e2e 记录在案**（2026-12-21，Qwen3.5-4B——sglang 1.0.0 线在 Mars 上的首次真卡 e2e）；omni 模型生成 e2e 待补（构建机暂无 omni 模型，见本目录 AGENTS.md）。
- **发布**：ACR digest `sha256:39bedc23…`（全量可经 `crane digest` 核验）；无独立代码仓 tag/Release（omni 线文档 = 本目录 README）。

## 2. 拉取镜像

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-omni-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950

# digest 核验（可选）
crane digest registry.cn-shanghai.aliyuncs.com/insi-tech/sglang-omni-mars:1.0.mars3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC210950
```

## 3. 启动容器

GPU 设备节点映射 + 大 shm + omni 模型目录挂载：

```bash
docker run --device /dev/htcd --device /dev/dri/renderD128 --device /dev/dri/renderD129 \
  --shm-size=16g -v /path/omni-model:/models/m <镜像> sgl-omni --help
```

镜像 ENV 已预置：

```text
HF_HUB_OFFLINE=1
TRANSFORMERS_OFFLINE=1
SGLANG_SKIP_SGL_KERNEL_VERSION_CHECK=1
SGLANG_GDN_CHUNK_H_NUM_STAGES=1
HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=3
SGLANG_FORCE_CONFIDENTIAL_COMPUTE=0
```

宿主机需已装配套 Mars 内核驱动（镜像内仅用户态）。

## 4. 推理服务

全部支持的启动方式（实证项已标注；本镜像 = omni 运行时 + 宿主 sglang 1.0.0 基座）。

1. **宿主 sglang 普通 serve 推理**（基座路径）：

   ```bash
   python -m sglang.launch_server --model-path <model> --host 0.0.0.0 --port 30000 \
     --trust-remote-code --attention-backend triton \
     --disable-decode-cuda-graph --disable-prefill-cuda-graph --skip-server-warmup
   ```

   简注：**已实证**——2026-12-21 基座 e2e（真卡 Qwen3.5-4B）：模型加载 4.98s（8.71GB）、KV cache 662676 tokens；`/generate` 连贯结构化中文答案（finish=stop，47 tokens；首请求 22.7s 含 triton JIT 服务中编译——本镜像早于 auto-warmup 默认启用，部署配置含 `--skip-server-warmup`）；`/v1/chat/completions`（enable_thinking:false）返回 "2"（finish=stop，2 tokens）。此为 sglang 1.0.0 线在 Mars 上的首次真卡 e2e。注意 `--disable-cuda-graph` 在 sglang 1.0 已移除（decode/prefill 两个专用 flag 分设）。

2. **sgl-omni CLI（omni/语音/TTS pipeline）**：

   ```bash
   sgl-omni --help
   ```

   简注：omni 服务面 = `sgl-omni` CLI（console script）+ `omni` sglang serve backend 插件；具体 serve 命令依模型/pipeline 而定（见上游 sglang-omni 文档）。**CLI 挂载已实证**（`sgl-omni --help` 正常退出）；omni 模型生成 e2e 待补（构建机暂无 omni 模型）——模型到位后补跑回填。

边界说明：本镜像无 auto-warmup（早于 sglang-mars #24 默认启用）——需要开箱首请求不冷的部署请用 sglang-mars 线 A3 镜像（`../sglang-mars/SGLANG-100-README.md`）。

## 5. 性能测试

本镜像无 C1 性能数据（omni 模型未到位、基准未跑）。**宿主基座性能参照**：基座 = sglang 1.0.0 线，A3 配置实测见 `../sglang-mars/SGLANG-100-README.md` §5（同基座、含 auto-warmup 的新版镜像）。

## 6. 注意事项

- **1.0.0 CLI flag 差异**：`--disable-cuda-graph` 已移除 → `--disable-decode-cuda-graph` / `--disable-prefill-cuda-graph` 分设（0.5.x 线写法在 1.0 基座上报错）。
- **本镜像无 auto-warmup**（早于 sglang-mars #24 默认启用）：部署配置含 `--skip-server-warmup`；首真实请求承担 JIT/首调税（e2e 记录 22.7s 即此）。需要开箱首请求不冷的部署 → 用 sglang-mars 线 A3 镜像（`../sglang-mars/SGLANG-100-README.md`）。
- **omni 模型 e2e 待补**：门禁第 4 项（omni/语音模型生成）——模型到位后补跑并回填本目录 AGENTS.md。
- **relay 传输后端**（nixl/mooncake）休眠：多阶段运行时的 relay 面不在当前验证范围（见本目录 AGENTS 已知限制）。
- 镜像内仅用户态驱动；宿主机需配套 Mars 内核驱动。
