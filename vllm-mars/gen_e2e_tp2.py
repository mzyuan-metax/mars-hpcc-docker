"""vllm-mars 镜像生成 e2e — TP=2 变体（12-17 真机已验证拓扑）。

与 gen_e2e.py 相同，但 tensor_parallel_size=2（2×Mars GPU）。
若 TP=1 在 mars 栈上段错误（HCCL 单卡初始化路径已知问题候选），
用本变体做 e2e 门禁。
"""
from vllm import LLM, SamplingParams


def main():
    llm = LLM(
        model="/models/qwen35-4b",
        tensor_parallel_size=2,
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
    print("GEN_E2E_TP2_OK")


if __name__ == "__main__":
    main()
