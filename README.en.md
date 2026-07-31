# WhatsApp AI Agent — n8n Template

> A production-derived n8n template for WhatsApp AI agents. Redis-based message debouncing, PostgreSQL-backed knowledge, admin commands over WhatsApp itself, and clean handoff to a human agent.

[Versão em português](README.md)

---

## The problem

Building a WhatsApp AI agent looks simple until a real customer talks to it. Then the problems no tutorial mentions show up:

- **People type in fragments.** "hi" / "good afternoon" / "I wanted to ask" / "about the service" — four messages in six seconds. A naive agent replies four times, and each reply ignores what came next.
- **Knowledge is trapped in the prompt.** Price changed? Edit the workflow, test, publish.
- **There's no off switch.** The customer wants a human and the bot keeps talking over them.
- **The human gets no context.** The conversation is handed over cold.

This template solves those four. It is not a teaching example: it is the structure of an agent serving real customers, with the branding and business rules stripped out.

---

## Architecture

```mermaid
flowchart TB
    W[WhatsApp] --> EV[Evolution API]
    EV -->|webhook| F

    subgraph N8N[n8n]
        F[Filter and extract] --> NT{Non-text?}
        NT -->|yes| RESP1[Canned reply]
        NT -->|no| CMD{Admin command?}
        CMD -->|yes| ADM[Pause / resume / register]
        CMD -->|no| BV{New contact?}
        BV -->|yes| WELC[Welcome sequence]
        BV -->|no| DEB[Debounce]
        DEB --> AI[AI Agent]
        AI --> ENC{Close tag?}
        ENC -->|yes| HAND[Summary to human]
        ENC -->|no| OUT[Send reply]
    end

    DEB <--> RD[(Redis)]
    AI <--> PG[(PostgreSQL)]
    OUT --> EV
```

---

## The debouncing pattern

This is the core piece, and the hardest one to get right from scratch. Think of it as a **coat check with a ticket**:

```mermaid
sequenceDiagram
    participant C as Customer
    participant R as Redis
    participant W as Workflow

    C->>W: "hi"
    W->>R: append to the coat check
    W->>R: issue ticket A
    Note over W: wait 10s
    C->>W: "I wanted to ask about the service"
    W->>R: append to the coat check
    W->>R: issue ticket B (overwrites A)
    Note over W: wait 10s
    W->>R: is the ticket still A?
    Note over W: no — this run discards itself
    W->>R: is the ticket still B?
    Note over W: yes — proceed
    W->>R: collect the full text
    W->>C: one reply, to the whole request
```

Every incoming message is appended to a Redis list and issues a fresh ticket. After the wait, the run checks whether **it still holds the current ticket**. If another message arrived meanwhile, the run discards itself — no duplicate replies, no race condition, no external queue.

The result: customers write the way they would to a person, and get a single reply that accounts for everything they said.

---

## What's included

| Feature | How it works |
|---|---|
| **Message debouncing** | Redis accumulation with stale-run discard (10 s, configurable) |
| **Database-backed knowledge** | Three tables injected into the prompt at runtime — changing a price is an `UPDATE`, not a deploy |
| **Conversation memory** | Per-contact history in Redis, with the agent's reply written back |
| **Controlled welcome flow** | Fixed sequence sent by the workflow, not the model, with database marking so it never repeats |
| **Admin commands** | Pause and resume the agent, register a contact — over WhatsApp, without opening n8n |
| **Human handoff** | The model emits a close tag; the workflow strips it from the reply and notifies the human with a summary |
| **Handoff cooldown** | A closed conversation stays silent for 12 h so the human can take over without the bot cutting in |
| **Non-text messages** | Audio, image, video, sticker, location, contact and document each get an appropriate reply |
| **Global kill switch** | One database row turns the whole agent on and off |

---

## Requirements

- n8n (self-hosted or cloud) with access to code nodes
- [Evolution API](https://github.com/EvolutionAPI/evolution-api) connected to a WhatsApp number
- PostgreSQL 14+
- Redis
- An LLM API key (the template uses Anthropic; swapping the model node is enough to use another)

---

## Installation

**1. Database**

```bash
createdb my_agent
psql -U postgres -d my_agent -f sql/schema.sql
```

The schema ships with sample data so the agent replies with something from the very first test.

**2. n8n credentials**

Create these before importing the workflow:

- **PostgreSQL** — pointing at the database above
- **Redis**
- **Anthropic** (or your preferred model provider)

**3. Import the workflow**

n8n → **Import from File** → `workflow/whatsapp-agent-template.json`

**4. Replace the placeholders**

Search the workflow for `SUBSTITUA_` and fill in:

| Placeholder | What it is |
|---|---|
| `SUBSTITUA_EVOLUTION` | Your Evolution API host |
| `SUBSTITUA_INSTANCIA` | WhatsApp instance name |
| `SUBSTITUA_APIKEY` | Evolution key — see the security note below |

Admin numbers appear as `5500000000001`, `5500000000002` and `5500000000003` in the code nodes and commands. Replace them with real ones (digits only, including country code).

**5. Webhook**

In the webhook node, copy the production URL and configure it on your Evolution instance for the `messages.upsert` event.

**6. Customise**

Populate the three knowledge tables and edit the system prompt in the **AI Agent** node. The `SUBSTITUA` markers in the prompt show what needs defining: identity, tone and service area.

---

## Security note

The Evolution key sits in the HTTP nodes as a header. **The recommended practice is to create a Header Auth credential in n8n** (name `apikey`, value your key) and point the nodes at it, rather than leaving the value inside the workflow.

The reason is straightforward: a key embedded in the workflow travels with every export, and one unreviewed export leaks it. A credential lives in n8n's encrypted store and never appears in the JSON.

It is also worth using the **instance token** rather than Evolution's global key: the global key grants access to every instance on the server, while the instance token grants access to just one.

---

## Repository layout

```
workflow/
  whatsapp-agent-template.json   # 89 nodes, ready to import
sql/
  schema.sql                     # 7 commented tables, with sample data
.env.exemplo                     # required variables
```

---

## Status and limitations

- **Audio transcription is not included.** The agent currently replies to voice notes asking for text. Adding transcription is the next planned step.
- **The Evolution key ships as an HTTP header**, mirroring the original implementation. Migrating it to a credential is the first recommended change (see above).
- **Evolution API is unofficial.** It connects to WhatsApp as a paired device. It is free and charges nothing per message, but a number can be blocked if its behaviour looks like spam, and the protocol can change without notice. For reactive use — replying to people who wrote first — the risk is low. For bulk outbound messaging, consider Meta's official API.
- **Tested on self-hosted n8n.** Other versions may need a node parameter adjusted.
- The system prompt is a **neutral skeleton**: it keeps the tag structure that works well with current models, but the content has to be written for your business.

---

## Origin

This template was extracted from a production agent serving real customers. Branding, names, phone numbers, credentials and all business content were removed — what remains is the architecture, which is the reusable part.

The same pattern backs agents across four different domains: veterinary services, scrap collection, electrical engineering consulting and internal scheduling.

---

## License

MIT — use, modify and distribute freely.

## Author

**César Alves** — Environmental and Sanitary Engineer working with automation and AI agents.
[LinkedIn](https://linkedin.com/in/cesar-ai) · [GitHub](https://github.com/cesarslacklife)
