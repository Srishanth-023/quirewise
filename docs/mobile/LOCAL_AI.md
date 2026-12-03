# Quirewise Android - On-Device Local AI Architecture

## 1. Mobile Constraints & Guardrails

Desktop uses `llama-server.exe` with `SmolLM2-360M-Instruct` (`386 MB` Q8_0 GGUF). Running LLMs on Android requires strict thermal, battery, and RAM protections:
- **Minimum RAM Gate**: Query `ActivityManager.MemoryInfo.totalMem` & `availMem` before loading models; refuse or warn on `< 4 GB` RAM devices (`SmolLM2-360M Q8_0` requires ~`550-750 MB` total arena + KV cache with 2048 context).
- **In-Process Native Engine (No Open Loopback Server)**: Desktop `llama-server.exe` opens `127.0.0.1:<port>`. On Android, `llama.cpp` compiles directly into a native `.so` (`arm64-v8a` with NEON/dotproduct, `x86_64`) invoked cleanly in-process inside the worker/inference boundary without exposing any localhost socket!
- **Prompt Injection Defense**: Reuses `crates/application/src/tools/aikit.rs` (`DATA_RULE`, bounded `PROMPT_CHARS = 5_000`, strict JSON parsing & output verification in `SmartSplit`, `AiSummarizer`, `TranslatePdf`). Model text output can never trigger shell, file, or network actions.
- **Honest Availability**: Until `libllama.so` CMake/NDK integration lands in Phase 4 and the user explicitly downloads an approved GGUF model, `SmartSplit`, `AiSummarizer`, and `TranslatePdf` display `Needs Model / Engine` clearly.
