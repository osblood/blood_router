# AI Models and Failover

Blood Router acts as a unified AI gateway for every app and agent on your Hero. Instead of hard-coding vendor URLs and API keys into individual services, you configure **Providers**, **Models**, and **Roles** once in the router.

## Providers, Models, and Roles

The AI subsystem separates credentials, concrete model IDs, and application intent into three clean layers:

1. **Providers** — upstream endpoints speaking OpenAI, Anthropic, OpenRouter, or native Hero protocols (such as `service:hero_voice/rpc`, `service:hero_provider_embedder/rest`, local GPU tunnels on `127.0.0.1`, or `peer:` remote Heroes). Each provider references a secret key name (for example `ANTHROPIC_API_KEY` or `GROQ_API_KEY`) rather than storing raw keys in plain text.
2. **Models** — individual chat, embedding, rerank, speech-to-text, text-to-speech, image, or video models attached to a provider, with one-click **Test…** verification.
3. **Roles** — stable semantic aliases (`fast`, `pro`, `expert`, `haiku`, `embed`, `embed_multilingual`, and custom roles) that resolve to an ordered list of models with automatic failover.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 4: The AI models → Roles view showing semantic roles, their ordered failover chains, live health status, and one-click Check controls." -->
![AI model roles and failover chains in Hero Router](../img/03_ai_roles.png)

## How Failover and Concurrency Work

When an application calls a role such as `expert`:

1. Blood Router resolves the role's ordered model chain (for example `wafer-kimi-pro` → `claude-sonnet-5.5` → fallback models) while respecting any configured capability or cost limits.
2. If the primary model fails or times out, the router automatically fails over to the next healthy model in the chain and flags unhealthy primary models in **Overview → Needs attention**.
3. Up to **32 callers** may wait on upstream AI inference concurrently (`ai_chat_start` queues politely when busy), while normal non-AI RPC traffic continues uninterrupted on separate worker lanes.

## OpenAI and Anthropic HTTP Doors

External tools, editors, and SDKs can talk directly to Blood Router over its local HTTP door using standard AI client libraries:

| Endpoint | Protocol | Typical Use |
|---|---|---|
| `/v1/chat/completions` | OpenAI Chat Completions (streaming & tools) | Coding assistants, CLI tools, OpenAI SDKs |
| `/v1/messages` | Anthropic Messages API | Claude-compatible clients and agents |
| `/v1/models` | OpenAI Models list | Lists configured models and roles |

Native Hero services call the `aimodels` RPC domain (`ai_chat`, `ai_chat_start` + `ai_chat_follow`, `ai_embed`, `ai_rerank`, `ai_transcribe`, `ai_speak`, `ai_image`, `ai_video_start`) directly over `rpc_bin.sock`.

## Configuring a Provider and Role

1. Open **Router → Secrets** and set the vendor API key (for example `ANTHROPIC_API_KEY` or `CEREBRAS_API_KEY`).
2. Open **AI models → Providers**, verify the provider is toggled **On** and its **Key secret** column shows `secret set`, or click **Add provider** for a custom endpoint.
3. Switch to **Models** and click **Test…** on a model to confirm live connectivity.
4. Switch to **Roles**, pick a role (or click **Add role**), arrange its fallback order, and click **Check…**.
5. Use **Try it** to send a live test prompt and **Activity** to inspect recent call counts, latency, errors, and estimated spend.
