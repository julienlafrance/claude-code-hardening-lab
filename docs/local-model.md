# Running Claude Code on a local model

Notes from setting up the model gateway in July 2026: Claude Code 2.1.191, LiteLLM 1.89.4, Ollama, one GPU
with 12 GB. The outputs were not kept and nothing here has been run again since; the sessions that were
recorded are in [`evidence/injection-live/`](evidence/injection-live/).

This LiteLLM entry worked:

```yaml
  - model_name: qwen3:8b
    litellm_params:
      model: ollama_chat/qwen3:8b
      api_base: http://ollama:11434
      num_ctx: 32768
      think: false
    model_info:
      supports_function_calling: true
```

Each setting answers a problem met on the way:

- **`ollama_chat/` and a model with native tool calls.** With `qwen2.5-coder:14b` and `llama3.1:8b`, the tool
  call came back as plain text on the Anthropic endpoint of LiteLLM, and Claude Code ran nothing. `qwen3:8b`
  returned real `tool_use` blocks.
- **A model that accepts a `thinking` field.** Claude Code sends one with every request; the two models above
  answered HTTP 500.
- **`num_ctx: 32768`.** With 8192 the system prompt of Claude Code was cut, and the model answered beside the
  question.
- **`think: false`.** Otherwise the model sometimes kept reasoning until the timeout without calling a tool.
- **8B rather than 14B.** `qwen3:14b` with this context did not fit in 12 GB.

Claude Sonnet 5, reached through the same gateway with the API key kept on it, needed none of this.
