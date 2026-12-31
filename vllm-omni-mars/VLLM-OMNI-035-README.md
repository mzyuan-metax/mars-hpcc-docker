# VLLM-OMNI-035-README — vllm-omni-mars 0.35 线镜像（RC200027）

## 发布记录

| 项目 | 日期/内容 |
|------|-----------|
| 镜像构建 | 2026-12-20 |
| ACR 发布 | 2026-12-20（16 层，digest 见 §2） |
| 发布验证 | 构建时验证 + 容器探针全绿 + diffusion e2e（MiniMax-H3-Image t2i 1024×1024，DIFF_E2E_OK） |
| 状态 | 已发布（0.35 线；派生镜像，基础为 vllm-mars 0.35） |

## 1. 版本特性

- **构成**：vllm-mars 0.35 线基础镜像（RC200022 同批组件，原样继承）
  + vllm_omni 0.35.0rc1 + vllm_omni_mars 0.35.0+g1b0ec5b（含缓存 patch
  最终版）+ 真机验证闭包增量 132 pin（huggingface_hub 2.7.0→2.8.0，
  新增 diffusion/多模态依赖栈：diffusers/accelerate/librosa/soundfile/
  av/xformers/hctlassex 等）。
- **负载面**：LLM / TTS / 文生图 / 图生图 / 视频生成多模态服务
  （Qwen3-Omni、Qwen3-TTS、Qwen-Image、MiniMax-H3 系列模型族），
  OpenAI 兼容端点（`/v1/chat/completions`、`/v1/images/generations`、
  `/v1/videos/sync`、`/v1/audio/speech` 等）。
- **发布验证**（2026-12-20）：构建时验证（omni 双件版本 + entry-point
  `vllm_omni.platform_plugins=['mars']`）+ 容器探针全绿（平台探测
  HtsmlHpccPlatform、torchcodec）+ **diffusion e2e 通过**
  （MiniMax-H3-Image 容器内 t2i 1024×1024，DIFF_E2E_OK）。

组件版本一览（相对基础镜像的增量）：

| 组件 | 版本 |
|------|------|
| 基础 | vllm-mars 0.35 线镜像（组件版本一览见 `../vllm-mars/VLLM-035-README.md`） |
| vllm_omni | 0.35.0rc1+hpcc3.10.2.6.torch2.13.0 |
| vllm_omni_mars | 0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0（含缓存 patch 最终版） |
| 闭包增量 | 132 pin（requirements-omni.txt，真机 omni035 venv 差集） |
| huggingface_hub | 2.8.0（自基础镜像 2.7.0 升级） |

## 2. 拉取镜像

ACR 引用（公网）：

```
registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027
```

- **digest**：`sha256:73d8965b96ce8a3c7129798b2c20d7f562e590f9f88d048cd6999b31bbfe5ca3`（16 层，2026-12-20 推送）
- VPC 内网引用：把 `registry.cn-shanghai.aliyuncs.com` 换为
  `registry-vpc.cn-shanghai.aliyuncs.com`。

```bash
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027
# 或按 digest 拉取（内容寻址核验）：
docker pull registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars@sha256:73d8965b96ce8a3c7129798b2c20d7f562e590f9f88d048cd6999b31bbfe5ca3
```

> tag 前缀与基础 vllm-mars 镜像一致（同 SDK/torch/python/OS/架构），仅
> 框架名与 RC 时分不同。`RC` 前缀 = 非官方镜像标识。

## 3. 启动容器

GPU 直通方式与设备节点要求同 vllm-mars（`--device /dev/htcd` +
`--device /dev/dri/renderD*` + `--shm-size=16g`，不用 `--gpus`；设备节点
按宿主机 `ls /dev/htcd* /dev/dri/` 确认）。

```bash
# 2×Mars GPU 宿主机示例（交互 shell）
docker run -it --rm \
  --device /dev/htcd \
  --device /dev/dri/renderD128 \
  --device /dev/dri/renderD129 \
  --shm-size=16g \
  registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027

# omni 探针（判过：双件版本 + platform_plugins 含 mars）
docker run --rm \
  registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027 \
  python -c "
from importlib.metadata import version, entry_points
print(version('vllm_omni'), version('vllm_omni_mars'))
print([str(e.name) for e in entry_points(group='vllm_omni.platform_plugins')])"
```

镜像内置环境变量（无需手动设置）：

```text
USE_HUB_KERNELS=NO
HF_HUB_OFFLINE=1
TRANSFORMERS_OFFLINE=1
```

> `USE_HUB_KERNELS=NO`：transformers 5.x 的 hub-kernel 离线拉取在 mars 上
> 会崩溃，必须关闭（镜像已内置）。

## 4. 推理服务（全部支持的启动方式）

本镜像共支持 4 种启动方式（模型路径按实际替换；命令模式同 vllm-omni-mars
仓 `mars/QUICK_START.md`；各项注记验证等级——「镜像实测」= 本镜像发布
验证在案，「线级实测」= 0.35 线真机宿主机验证、镜像容器内未单独实测）：

1. **LLM 服务**（`vllm serve`，继承基础镜像能力，OpenAI 兼容 API；示例
   Qwen4-35B-A3B 双卡 TP=2）：

   ```bash
   docker run -d --name omni-serve \
     --device /dev/htcd \
     --device /dev/dri/renderD128 \
     --device /dev/dri/renderD129 \
     --shm-size=16g \
     -v /path/to/models:/models \
     -p 8000:8000 \
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027 \
     vllm serve /models/Qwen4-35B-A3B \
     --served-model-name qwen4 \
     --tensor-parallel-size 2 \
     --max-model-len 8192 \
     --gpu-memory-utilization 0.90 \
     --trust-remote-code \
     --port 8000
   ```

   注：与 `../vllm-mars/VLLM-035-README.md` §4 同配置。验证：基础镜像
   0.35 线真机实测；omni 镜像容器内未单独实测（镜像发布验证 = 探针 +
   diffusion e2e）。

2. **Diffusion 文生图 / 图生图**（`vllm-omni serve --omni`，文生图走
   `POST /v1/images/generations`；示例 MiniMax-H3-Image 单卡层式 offload）：

   ```bash
   docker run -d --name omni-diffusion \
     --device /dev/htcd \
     --device /dev/dri/renderD128 \
     --device /dev/dri/renderD129 \
     --shm-size=16g \
     -v /path/to/models:/models \
     -p 8000:8000 \
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027 \
     vllm-omni serve /models/MiniMax-H3-Image \
     --omni \
     --num-gpus 1 \
     --diffusion-offload-config '{"mode":"layer","components":["dit","text_encoder"]}' \
     --enforce-eager \
     --trust-remote-code \
     --init-timeout 3600 \
     --port 8000
   ```

   文生图请求（响应 `data[0].b64_json` 为 PNG base64）：

   ```bash
   curl -s http://127.0.0.1:8000/v1/images/generations \
     -H "Content-Type: application/json" \
     -d '{"prompt":"A glowing orange sun rises over a calm blue sea.","width":1024,"height":1024}' \
     -o out.json
   ```

   注：大模型 64 GiB 卡须层式 offload（`--enable-cpu-offload` 勿用，见
   §6）。验证：镜像实测（RC200027，DIFF_E2E_OK，t2i 1024×1024）。

3. **视频生成**（`vllm-omni serve --omni --task-type t2va/fl2va/ref2va`，
   走 `POST /v1/videos/sync`；示例 MiniMax-H3 首帧图生视频单卡）：

   ```bash
   docker run -d --name omni-video \
     --device /dev/htcd \
     --device /dev/dri/renderD128 \
     --device /dev/dri/renderD129 \
     --shm-size=16g \
     -e CUDA_VISIBLE_DEVICES=0 \
     -v /path/to/models:/models \
     -p 8000:8000 \
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027 \
     vllm-omni serve /models/MiniMax-H3 \
     --omni \
     --task-type fl2va \
     --num-gpus 1 \
     --diffusion-offload-config '{"mode":"layer","components":["dit","text_encoder"]}' \
     --enforce-eager \
     --trust-remote-code \
     --init-timeout 3600 \
     --port 8000
   ```

   请求示例（t2va 文生视频；fl2va 加 `input_reference=@first.png`）：

   ```bash
   curl -s -X POST http://127.0.0.1:8000/v1/videos/sync \
     -F 'prompt=A glowing orange sun rises over a calm blue sea.' \
     -F width=832 -F height=480 -F aspect_ratio=16:9 -F fps=24 \
     -F 'extra_params={"task":"t2va","duration":5.0,"audio_flow_shift":3.0}' \
     -o out.mp4
   ```

   注：双卡 TP2 路径加 `--num-gpus 2 --tensor-parallel-size 2 --usp 1
   --ring 1 --text-encoder-tp-size 2`；双卡 USP 须 `--ulysses-a2a-backend
   nccl`（见 §6）。验证：线级实测（0.35 线真机宿主机矩阵 22/22 + 4/4，
   2026-12-24）；镜像容器内未单独实测。

4. **音乐生成**（MiniMax-Music3，走 `POST /v1/audio/speech`；双卡部署配置
   必需——单卡默认配置在 64 GiB 卡不可用，见 §6）：

   ```bash
   docker run -d --name omni-music \
     --device /dev/htcd \
     --device /dev/dri/renderD128 \
     --device /dev/dri/renderD129 \
     --shm-size=16g \
     -e CUDA_VISIBLE_DEVICES=0,1 \
     -v /path/to/models:/models \
     -p 8000:8000 \
     registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC200027 \
     vllm-omni serve /models/MiniMax-Music3 \
     --omni \
     --trust-remote-code \
     --init-timeout 3600 \
     --stage-init-timeout 1800 \
     --deploy-config minimax_music3_2gpu.yaml \
     --port 8000
   ```

   请求示例（流式为 SSE `speech.audio.delta` base64 分块，客户端拼接）：

   ```bash
   curl -s http://127.0.0.1:8000/v1/audio/speech \
     -H "Content-Type: application/json" \
     -d '{"model":"/models/MiniMax-Music3","input":"歌词…","instructions":"温柔的中文流行歌曲，女声","response_format":"wav","max_new_tokens":200}' \
     -o out.wav
   ```

   注：验证为线级实测（0.35 线真机宿主机 11/11 例，2026-12-24）；镜像
   容器内未单独实测。

## 5. 性能测试

**历史版本数据未存（C1 1K/1K）**：本镜像为多模态/diffusion 镜像，发布
验证为 diffusion e2e 与容器探针，未做 LLM 并发基准测试；镜像容器内
C1 1K/1K 历史数据未存档。LLM 性能参考数据见
`../vllm-mars/VLLM-035-README.md` §5（基础镜像同栈）。

diffusion e2e 实测（发布验证记录，来源：根 `AGENTS.md` §7 发布记录
2026-12-20 行，MiniMax-H3-Image 容器内 t2i）：

```text
DIFF_E2E_OK
- /health 200（就绪 ~2.3 min）
- t2i 1024×1024 PNG 3.1 MB
- 生成耗时 11.0 s
- png_magic 校验通过
```

## 6. 注意事项

- **时代匹配硬约束**：omni 必须配套时代一致的 host vllm + vllm_mars
  （独立 venv/镜像）；跨版本线混搭会在 import 期失败（实证：0.32 omni
  骑 0.35 host 崩溃）。升级 vllm-mars 版本线时 omni 必须同步升线；
- **vllm_omni_mars 必须用含缓存 patch 的最终版 wheel**（0.35 线 =
  g1b0ec5b）；旧 release 资产（g987d06c 等）跑 diffusion 必崩，勿用；
- 大 diffusion 模型在 64 GiB 卡须**层模式 offload**
  （`--diffusion-offload-config '{"mode":"layer",...}'`）；
  `--enable-cpu-offload` 是模型级开关、DiT 整体仍超显存 → OOM，勿用；
- diffusion 双卡 USP 路径须 `--ulysses-a2a-backend nccl`（默认
  copy_engine a2a 在 mars 崩溃）；
- MiniMax-Music3 单卡默认部署配置在 64 GiB 卡不可用（stage-1 显存预算
  不足）→ 用双卡部署配置；流式输出为 SSE（`speech.audio.delta` base64
  分块），客户端需解析拼接；
- `USE_HUB_KERNELS=NO` 必须保持（镜像 ENV 已内置，勿覆盖为开启）；
- 音频模型依赖 soundfile 自带 libsndfile（manylinux wheel 已捆绑），
  无需额外系统库；
- 宿主机必须已装配套 Mars 内核驱动；设备节点按宿主机实际确认；停止服务
  后 `ht-smi` 复核显存归零。
