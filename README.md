# mars-hpcc-docker

Mars HTHPCC（沐曦 Mars GPU，X201 等）AI 推理/训练镜像的构建与发布仓库。
每个需要创建发布的镜像一个目录，目录内包含该镜像的 Dockerfile、构建脚本、
组件清单与运维规范（README.md + AGENTS.md）。

## 仓库结构

```
mars-hpcc-docker/
├── README.md                  # 本文件：总体规则与规范
├── AGENTS.md                  # Agent/运维操作手册（构建环境、物料、流程、踩坑）
├── tools/                     # 辅助工具（离线 deb 抓取、requirements 生成等）
├── vllm-mars/                 # vLLM 推理镜像（host vllm + vllm_mars + hcoplib + torch-mars）
├── vllm-omni-mars/            # 多模态 Omni 镜像（基于 vllm-mars 镜像叠加 vllm_omni 栈）
├── sglang-mars/               # SGLang 推理镜像（规划中）
└── llamacpp-mars/             # llama.cpp 镜像（规划中）
```

## 镜像仓库与命名空间

| 项 | 值 |
|----|----|
| 镜像地址（公网） | `registry.cn-shanghai.aliyuncs.com` |
| 镜像地址（VPC 内网） | `registry-vpc.cn-shanghai.aliyuncs.com` |
| 命名空间 | `insi-tech` |

## 框架名称（仓库名）

`vllm-mars`、`vllm-omni-mars`、`sglang-mars`、`llamacpp-mars` 等。
命名规则：`<AI框架名>-mars`（Mars HTHPCC 栈移植版）。

## 镜像 tag 规则

```
[AI框架版本(含SDK版本)]-torch版本-python版本-镜像操作系统-操作系统架构-RC日时分
```

示例：

```
registry.cn-shanghai.aliyuncs.com/insi-tech/vllm-mars:0.35.g17de166.hpcc3.10.2.6-torch2.13-py312-ubuntu22.04-amd64-RC192140
```

字段说明：

| 字段 | 说明 | 示例 |
|------|------|------|
| AI框架版本(含SDK版本) | 框架版本 + git sha + HPCC SDK 版本 | `0.35.g17de166.hpcc3.10.2.6`（wheel 本地版本 `0.35.0+g17de166.hpcc3.10.2.6` 的 tag 安全渲染，见下方注意事项 1） |
| torch版本 | `torch<主.次>` | `torch2.13`、`torch2.10`、`torch2.6` |
| python版本 | `py<主><次>` | `py312`、`py310`、`py38` |
| 镜像操作系统-操作系统架构 | 见下表 | `ubuntu22.04-amd64` |
| RC日时分 | `RC` + 日时分（DDHHMM），标识非官方构建版本 | `RC192140`（12月19日 21:40） |

操作系统-操作系统架构合法组合（示例，可扩展）：

- `ubuntu22.04-amd64`
- `ubuntu24.04-amd64`
- `kylinv10-arm64`
- `kylinv11-amd64`
- `kylinv11-arm64`

## 注意事项（硬性规则）

1. **Docker/OCI tag 不允许 `+` 字符**。wheel 文件名中的本地版本分隔符 `+`
   （如 `0.35.0+g17de166`）在镜像 tag 中一律渲染为 `.`
   （`0.35.g17de166`）。原始 `+` 形式仅用于 wheel/pip 版本，不得用于镜像 tag。
2. **AI 框架版本必须含 SDK 版本**（如 `hpcc3.10.2.6`）；框架 wheel 若无 SDK
   版本标识，必须重新编译后才能发布镜像。
3. **镜像 tag 必须带 `RC日时分` 标识**，与官方发布镜像区别，代表非官方版本。
   同一框架同一天多次构建，RC 时分不同即不同 tag。
4. 派生镜像（如 `vllm-omni-mars` 基于 `vllm-mars`）的 tag 前缀与基础镜像
   保持一致（框架版本/SDK/torch/python/OS/架构相同），仅框架名与 RC 时分不同。
5. 镜像内组件（torch/triton/hcoplib/vllm/vllm_mars/transformers 等）版本必须
   与 tag 声明一致；组件升级时同步升 tag，不得复用旧 tag。
6. 推送前必须通过各镜像目录 README 中定义的验证门禁（导入探针 + GPU 冒烟 +
   生成 e2e，按镜像而定）。

## 构建方式概述

所有镜像均为**离线构建**：构建机（真机，air-gapped）上以基础镜像 + 本地物料
（驱动/SDK 安装包、预编译 wheel、conda Python 环境）逐层安装，全程不联网。
基础镜像 `ubuntu:22.04` 等需以 `docker save` 离线包形式预先上传到构建机
`docker load` 后使用。具体物料清单与步骤见各镜像目录及根 `AGENTS.md`。

## 发布流程概述

1. 构建机完成构建 + 验证门禁；
2. `docker save` 导出镜像离线包，传回有外网的发布机；
3. 发布机用 crane（或 docker）按上述命名规则打 tag 并推送到
   `registry.cn-shanghai.aliyuncs.com/insi-tech/<框架名>`；
4. 在仓库台账（各镜像 AGENTS.md 的发布记录表）登记：tag、组件版本、验证结果、日期。