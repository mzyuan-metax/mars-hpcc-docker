# vllm-omni-mars 镜像

在 **vllm-mars 镜像之上**叠加多模态 Omni 栈的镜像：vllm_omni（框架）+
vllm_omni_mars（Mars 插件，含 rank-safe KV-cache patch）+ 真机验证过的
闭包增量（132 pin，来自真机 omni035 venv：探针 + 生成 e2e 全通过）。
支持 LLM / TTS / 文生图 / 图生图等多模态负载（Qwen3-Omni、Qwen3-TTS、
Qwen-Image、MiniMax-H3-Image 等模型族）。

## 镜像全称（当前发布线 0.35）

```
registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC<DDHHMM>
```

> tag 前缀与基础 vllm-mars 镜像一致（同 SDK/torch/python/OS/架构），仅
> RC 时分不同——**omni 必须配套时代一致的 host vllm + vllm_mars**，禁止
> 跨版本线混搭（0.32 omni 骑 0.35 host 会在 import 期失败，实证在案）。

## 与 vllm-mars 的关系

```
vllm-omni-mars = vllm-mars（基础镜像，原样继承）
               + vllm_omni      0.35.0rc1+hpcc3.10.2.6.torch2.13.0
               + vllm_omni_mars 0.35.0+g1b0ec5b.hpcc3.10.2.6.torch2.13.0（最终版，含缓存 patch）
               + 闭包增量 132 pin（requirements-omni.txt）
```

闭包增量要点（相对 vllm-mars 基础镜像）：

- **升级**：`huggingface_hub 2.7.0 → 2.8.0`；
- **新增 mars 算子轮子**：apex、mamba-ssm、flash-attn-3、block-sparse-attn、
  causal-conv1d、dropout-layer-norm、rotary-emb、qwen-sparse-attn、
  sageattention、spargeattention、spconv、xentropy-cuda-lib、xformers、
  hctlassex 等（diffusion/多模态模型依赖）；
- **新增纯 Python 栈**：diffusers 0.40.0、accelerate 1.12.0、librosa、
  soundfile 0.14.0（自带 libsndfile，无需系统库）、av 19.1.0、imageio、
  scipy、scikit-learn、torchsde、x-transformers、cosmos-guardrail、
  numpy 2.5.5 等及其依赖链。

## 构建

```bash
# 前置：同机已构建 vllm-mars（默认基础镜像 = vllm-mars:dev-ubuntu22.04-amd64）
# 物料：~/mars-hpcc-docker-materials/omni-wheels/（tools/resolve_omni_wheels.py 收集）
cd vllm-omni-mars
bash build.sh
# 产出: registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-omni-mars:<tag>
#       + 本地别名 vllm-omni-mars:dev-ubuntu22.04-amd64
```

常用覆盖变量：`BASE_IMAGE`（ACR 全名或本地别名）、`RC_TAG`、
`VLLM_OMNI_VERSION`/`VLLM_OMNI_MARS_VERSION`、`OMNI_WHEELS_DIR`。

## 运行

```bash
# GPU 冒烟（同 vllm-mars）
docker run --rm --gpus all <镜像> python -c "
import torch; assert torch.cuda.is_available(); print('ok')"

# 多模态服务示例（文生图）
docker run --gpus all -v /path/Qwen-Image-2.1:/models/qwen-image -p 8000:8000 <镜像> \
  vllm serve /models/qwen-image --trust-remote-code --max-model-len 4096

# 探针（容器内）
docker run --rm <镜像> python -c "
from importlib.metadata import version, entry_points
print(version('vllm_omni'), version('vllm_omni_mars'))
print([str(e.name) for e in entry_points(group='vllm_omni.platform_plugins')])"
```

镜像内已设 `USE_HUB_KERNELS=NO`（transformers 5.x hub-kernel 离线拉取在
mars 上会崩，必须关闭）；`HF_HUB_OFFLINE=1`/`TRANSFORMERS_OFFLINE=1` 继承自
基础镜像。

## 验证门禁（发布前必过）

1. **GPU 冒烟**：同 vllm-mars；
2. **omni 探针**：`vllm_omni.platform_plugins` entry-point 注册、插件导入、
   平台探测（`_detect_mars_with_htsml() → True`）、HpccPlatform 导出；
3. **CLI**：omni CLI `--help` rc=0；
4. **生成 e2e**：
   - LLM/TTS：dummy 合成模型生成循环（omni-e2e 脚手架口径，OMNI_E2E_OK）；
   - diffusion：Qwen-Image-2.1 / MiniMax-H3-Image 文生图单卡出图
     （/mnt/data1/models 下有模型）。

## 已知限制

- vllm_omni_mars 必须用**含缓存 patch 的最终 wheel**（0.35 线 = `g1b0ec5b`；
  旧 `g987d06c` 等 release 旧资产跑 diffusion 必崩，勿用）；
- omni 与 host vllm 时代强绑定：升级 vllm-mars 线时 omni 必须同步升线；
- 音频模型（TTS/音频输出）依赖 soundfile 自带 libsndfile（manylinux wheel
  已捆绑），无需额外系统库。