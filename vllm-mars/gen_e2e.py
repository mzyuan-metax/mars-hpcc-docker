"""vllm-mars 镜像生成 e2e（真卡验证门禁用）。

注意：必须带 `if __name__ == "__main__":` 守卫——vllm V1 用 spawn 启动
EngineCore，子进程会 re-import 主模块；无守卫时子进程重入 LLM() 导致
嵌套初始化崩溃（容器内段错误 / 宿主 RuntimeError 均源于此）。
"""
from vllm import LLM, SamplingParams


def main():
    llm = LLM(
        model="/models/qwen35-4b",
        trust_remote_code=True,
        enforce_eager=True,
        gpu_memory_utilization=0.85,
        max_model_len=4096,
        seed=0,
    )
    outs = llm.generate(
        ["用一句话解释相对论。", "Hello, world!"],
        SamplingParams(max_tokens=48, temperature=0.0),
    )
    for o in outs:
        print("OUT:", o.outputs[0].text[:200].replace("\n", " "))
    print("GEN_E2E_OK")


if __name__ == "__main__":
    main()
