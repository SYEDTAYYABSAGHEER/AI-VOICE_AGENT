# 🎙️ AI Voice Agent Platform

A production-ready, scalable AI Voice Agent Platform built with **Elixir + Phoenix Framework**.
Automates inbound & outbound phone calls with natural AI conversation, multi-language support (Hindi + other Indian languages), and AI voice cloning — all managed through a real-time Phoenix LiveView dashboard.

---

## 📋 Table of Contents

- [Architecture Overview](#architecture-overview)
- [Key Features](#key-features)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Configuration](#configuration)
- [Call Flow](#call-flow)
- [API Reference](#api-reference)
- [CRM Integrations](#crm-integrations)
- [Language Support](#language-support)
- [Voice Cloning](#voice-cloning)
- [Deployment](#deployment)
- [Scaling](#scaling)

---

## 🏗️ Architecture Overview

```
                          ┌─────────────────────────────────────┐
                          │         TWILIO PLATFORM              │
                          │  (Phone calls, Media Streams, SMS)   │
                          └──────────────┬──────────────────────┘
                                         │ WebSocket (μ-law audio)
                                         ▼
┌──────────────────────────────────────────────────────────────────────┐
│                    PHOENIX APPLICATION (Elixir OTP)                   │
│                                                                        │
│  ┌─────────────┐  ┌──────────────────────────────────────────────┐   │
│  │  LiveView   │  │            CALL PIPELINE                       │   │
│  │  Dashboard  │  │                                                │   │
│  │  (Real-time │  │  TwilioStreamHandler (WebSock)                 │   │
│  │   via WS)   │  │       ↓                                        │   │
│  └─────────────┘  │  CallSession (GenServer per call)              │   │
│                   │       ↓            ↓            ↓              │   │
│  ┌─────────────┐  │  SpeechToText  LLMService  TextToSpeech        │   │
│  │  REST API   │  │  (Deepgram/   (GPT-4o/    (ElevenLabs/         │   │
│  │  (JSON)     │  │   Sarvam/      Claude)     Sarvam/Azure)       │   │
│  └─────────────┘  │   Azure)                                       │   │
│                   └──────────────────────────────────────────────┘   │
│                                                                        │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────────┐   │
│  │  Oban Jobs   │  │   PubSub     │  │   Registry               │   │
│  │  (PostCall,  │  │   (LiveView  │  │   (Active call sessions)  │   │
│  │   Campaigns, │  │    updates)  │  │                            │   │
│  │   CrmSync)   │  └──────────────┘  └──────────────────────────┘   │
│  └──────────────┘                                                      │
└──────────────────────────────────────────────────────────────────────┘
         │                    │                    │
         ▼                    ▼                    ▼
   ┌──────────┐        ┌───────────┐        ┌───────────────┐
   │PostgreSQL│        │  Redis    │        │  CRM Systems  │
   │(Ecto)    │        │(Sessions, │        │  Zoho/Bitrix/ │
   └──────────┘        │ Cache)    │        │  Salesforce   │
                       └───────────┘        └───────────────┘
```

**Why Elixir/Phoenix?**
- **Actor model (OTP)**: Each active call runs as its own isolated GenServer process. 1 crash never affects other calls.
- **Concurrency**: Handle hundreds of simultaneous calls on a single node (BEAM VM is designed for this).
- **LiveView**: Real-time dashboard without writing JavaScript — WebSocket-backed, server-rendered UI.
- **Fault tolerance**: Supervision trees automatically restart failed processes.
- **Low latency**: Critical for voice — Elixir processes communicate in microseconds.

---

## ✨ Key Features

| Feature | Details |
|---|---|
| **Inbound Calls** | Twilio → Phoenix WebSocket → AI pipeline → response |
| **Outbound Campaigns** | Bulk dialing with concurrency control, call windows, retry logic |
| **Real-time Pipeline** | STT → Language Detection → LLM → TTS in under 1.5s typical latency |
| **Multi-Language** | English (IN), Hindi, Tamil, Telugu, Kannada, Malayalam, Marathi, Gujarati, Punjabi, Bengali |
| **Voice Cloning** | Upload 3–10 audio samples → ElevenLabs creates a custom voice in minutes |
| **Conversation Memory** | Full context window maintained per call (last 20 turns) |
| **CRM Sync** | Auto-creates leads/contacts + logs call activity post-call |
| **Live Dashboard** | Phoenix LiveView — real-time transcript, active calls, KPIs |
| **Webhooks** | Fire events on call.started, call.ended, call.transcribed |
| **REST API** | Full CRUD for agents, campaigns, contacts, analytics |
| **Voice AMD** | Twilio answering machine detection — skip voicemails automatically |

---

## 🛠️ Tech Stack

### Core
| Layer | Technology |
|---|---|
| **Language** | Elixir 1.15 |
| **Framework** | Phoenix 1.7 |
| **Realtime UI** | Phoenix LiveView |
| **Database** | PostgreSQL 16 (via Ecto) |
| **Cache / Sessions** | Redis 7 (via Redix) |
| **Background Jobs** | Oban (PostgreSQL-backed) |
| **WebSocket** | WebSock / Bandit |
| **Auth** | Guardian (JWT) + session-based |

### AI / Voice APIs
| Service | Provider | Purpose |
|---|---|---|
| **STT (English/Multi)** | Deepgram Nova-2 | Speech-to-text, auto language detection |
| **STT (Hindi/Indic)** | Sarvam AI | Optimized for 10 Indian languages |
| **STT (Fallback)** | Azure Speech (centralindia) | Strong Indian accent support |
| **LLM** | OpenAI GPT-4o | Conversation generation |
| **LLM (alt)** | Anthropic Claude | Alternative LLM |
| **TTS** | ElevenLabs | High-quality voice synthesis + cloning |
| **TTS (Hindi/Indic)** | Sarvam AI (Bulbul v1) | Natural-sounding Indic TTS |
| **TTS (Fallback)** | Azure Neural TTS | Indian Neural voices |
| **Telephony** | Twilio | Calls, Media Streams, phone numbers |

---

## 📁 Project Structure

```
ai_voice_agent/
├── config/
│   ├── config.exs          # Base config (Oban queues, endpoints)
│   ├── dev.exs             # Dev database, live reload
│   ├── prod.exs            # Production settings
│   └── runtime.exs         # Runtime env vars (API keys, URLs)
│
├── lib/
│   ├── ai_voice_agent/                    # Business logic (contexts)
│   │   ├── application.ex                 # OTP supervision tree
│   │   ├── repo.ex                        # Ecto repo
│   │   ├── analytics.ex                   # KPI queries
│   │   │
│   │   ├── accounts/                      # Users, organizations, API keys
│   │   ├── agents/                        # Voice agent CRUD + config
│   │   │   └── voice_agent.ex
│   │   ├── calls/                         # Call lifecycle
│   │   │   ├── call.ex                    # Schema
│   │   │   ├── call_session.ex            # GenServer (live call state)
│   │   │   └── conversation_store.ex      # Redis conversation cache
│   │   ├── campaigns/                     # Outbound campaign management
│   │   ├── contacts/                      # Contact management
│   │   ├── integrations/
│   │   │   └── crm_service.ex             # Zoho / Bitrix24 / Salesforce / HubSpot
│   │   ├── services/
│   │   │   ├── speech_to_text.ex          # Deepgram + Sarvam + Azure STT
│   │   │   ├── text_to_speech.ex          # ElevenLabs + Sarvam + Azure TTS
│   │   │   ├── llm_service.ex             # OpenAI / Anthropic
│   │   │   └── twilio_service.ex          # Twilio API client
│   │   └── workers/
│   │       └── workers.ex                 # Oban workers (PostCall, Outbound, VoiceClone)
│   │
│   └── ai_voice_agent_web/                # Phoenix web layer
│       ├── router.ex                      # All routes
│       ├── endpoint.ex
│       ├── channels/
│       │   └── twilio_stream_handler.ex   # WebSocket handler for media streams
│       ├── controllers/
│       │   ├── twilio_controller.ex       # TwiML + webhooks
│       │   └── api/                       # REST API controllers
│       ├── live/                          # LiveView pages
│       │   ├── dashboard_live.ex          # Main dashboard
│       │   ├── calls_live_show.ex         # Live call transcript
│       │   ├── agents_live.ex             # Agent CRUD + voice cloning UI
│       │   └── campaigns_live.ex          # Campaign management
│       └── plugs/
│           └── auth.ex                    # JWT / API key / session auth
│
├── priv/
│   └── repo/
│       ├── migrations/                    # All DB migrations
│       └── seeds.exs                      # Demo data
│
├── .env.example            # All required environment variables
├── docker-compose.yml      # Full stack Docker setup
├── Dockerfile
└── mix.exs                 # Dependencies
```

---

## 📦 Prerequisites

| Requirement | Version | Notes |
|---|---|---|
| Elixir | ≥ 1.15 | Install via `asdf` or `mise` |
| Erlang/OTP | ≥ 26 | Installed alongside Elixir |
| PostgreSQL | ≥ 15 | Local or Docker |
| Redis | ≥ 7 | Local or Docker |
| Node.js | ≥ 18 | For asset compilation |
| ffmpeg | Any | Audio format conversion (MP3 → μ-law) |

**External API accounts required:**
- [Twilio](https://twilio.com) — phone numbers + Media Streams
- [OpenAI](https://platform.openai.com) — GPT-4o
- [ElevenLabs](https://elevenlabs.io) — voice synthesis + cloning
- [Deepgram](https://deepgram.com) — speech-to-text
- [Sarvam AI](https://sarvam.ai) — Hindi/Indic STT + TTS

---

## 🚀 Quick Start

### 1. Clone and install dependencies

```bash
git clone https://github.com/your-org/ai-voice-agent.git
cd ai_voice_agent

# Install Elixir dependencies
mix deps.get

# Install Node.js assets
cd assets && npm install && cd ..
```

### 2. Set up environment variables

```bash
cp .env.example .env
# Edit .env and fill in all API keys
```

### 3. Start infrastructure (PostgreSQL + Redis)

```bash
# Using Docker:
docker-compose up -d db redis

# Or install locally and ensure they're running
```

### 4. Set up the database

```bash
# Create DB, run migrations, seed demo data
mix ecto.setup
```

This creates:
- Database schema (all tables)
- Demo org + admin user (`admin@demo.com` / `demo1234`)
- 3 sample voice agents

### 5. Start the Phoenix server

```bash
mix phx.server
```

Open [http://localhost:4000](http://localhost:4000)

### 6. Expose to Twilio (for call testing)

Twilio needs to reach your local server. Use ngrok:

```bash
ngrok http 4000
# Copy the https URL, e.g. https://abc123.ngrok.io
```

In your `.env`:
```
PHX_HOST=abc123.ngrok.io
```

In Twilio Console → Phone Numbers → your number:
- **Voice webhook**: `https://abc123.ngrok.io/twilio/voice/inbound`
- **Status callback**: `https://abc123.ngrok.io/twilio/status`

---

## ⚙️ Configuration

### Oban Job Queues

Defined in `config/config.exs`:

| Queue | Concurrency | Purpose |
|---|---|---|
| `calls` | 50 | Post-call processing (summary, sentiment) |
| `campaigns` | 30 | Outbound dialing |
| `transcription` | 30 | STT processing |
| `crm_sync` | 20 | CRM contact sync |
| `voice_cloning` | 5 | ElevenLabs voice cloning jobs |
| `analytics` | 10 | Analytics events |

Increase concurrency in `config.exs` to handle more simultaneous operations.

### Language Detection

The STT service automatically routes to the optimal provider:

```elixir
# In services/speech_to_text.ex
# Indic languages → Sarvam AI
@indic_languages ~w(hi-IN ta-IN te-IN kn-IN ml-IN mr-IN gu-IN pa-IN bn-IN od-IN)

# English/multilingual → Deepgram Nova-2
# Fallback → Azure Speech (centralindia)
```

### Voice Provider Routing

```elixir
# In services/text_to_speech.ex
defp choose_provider(agent, language) do
  cond do
    agent.voice_provider == "sarvam" -> :sarvam
    agent.voice_provider == "azure" -> :azure
    indic_language?(language) and is_nil(agent.voice_id) -> :sarvam
    true -> :elevenlabs  # default (supports cloned voices)
  end
end
```

---

## 📞 Call Flow

### Inbound Call

```
1. Caller dials Twilio number
2. Twilio POST → /twilio/voice/inbound
3. Phoenix looks up agent for that number
4. Creates Call record in DB
5. Returns TwiML: <Connect><Stream url="wss://your-host/twilio/stream/CALL_ID">
6. Twilio opens WebSocket to StreamController
7. StreamController upgrades to TwilioStreamHandler (WebSock)
8. CallSession GenServer starts (registered in Registry)
9. Greeting audio sent to Twilio → Caller hears it
10. Audio chunks stream in real-time:
    - TwilioStreamHandler receives base64 μ-law audio
    - Forwards to CallSession.push_audio/2
    - CallSession buffers audio, runs VAD
    - When silence detected → triggers pipeline:
      a. SpeechToText.transcribe/2   (Deepgram/Sarvam)
      b. LanguageDetector.detect/1   (if auto-detect on)
      c. LLMService.complete/2       (GPT-4o with full context)
      d. TextToSpeech.synthesize/3   (ElevenLabs/Sarvam)
    - Audio response sent back to TwilioStreamHandler
    - TwilioStreamHandler sends to Twilio WebSocket
    - Twilio plays audio to caller
11. Call ends → Twilio posts to /twilio/status
12. Oban PostCallWorker runs:
    - Generates summary (LLM)
    - Detects sentiment
    - Syncs to CRM
    - Fires webhooks
    - Updates analytics
```

### Outbound Campaign

```
1. Campaign created with contact list
2. CampaignsLive triggers Campaigns.start_campaign/1
3. Oban OutboundCallWorker jobs enqueued (one per contact)
4. Workers respect: call window hours, timezone, concurrent_calls limit
5. Each worker calls TwilioService.initiate_outbound_call/1
6. Twilio dials the contact
7. On answer → Twilio fetches /twilio/voice/outbound TwiML
8. Same WebSocket stream flow as inbound (step 6–12 above)
9. Campaign stats updated in real-time via PubSub
```

---

## 🌐 API Reference

All API endpoints are under `/api/v1/`. Authentication via `X-Api-Key` header.

### Voice Agents

```bash
# List agents
GET /api/v1/agents

# Create agent
POST /api/v1/agents
{
  "name": "Sales Bot",
  "use_case": "lead_gen",
  "primary_language": "hi-IN",
  "supported_languages": ["hi-IN", "en-IN"],
  "voice_provider": "elevenlabs",
  "llm_model": "gpt-4o",
  "greeting_message": "Namaste! Kaise madad kar sakta hoon?"
}

# Start voice cloning
POST /api/v1/agents/:id/clone-voice
# (multipart form with audio samples)
```

### Calls

```bash
# Initiate outbound call
POST /api/v1/calls
{
  "agent_id": "uuid",
  "to": "+919876543210"
}

# Get call with transcript
GET /api/v1/calls/:id

# Get transcript only
GET /api/v1/calls/:id/transcript

# End active call
POST /api/v1/calls/:id/end
```

### Campaigns

```bash
# Create campaign
POST /api/v1/campaigns
{
  "name": "Q1 Lead Follow-up",
  "voice_agent_id": "uuid",
  "concurrent_calls": 10,
  "call_window_start": "09:00",
  "call_window_end": "18:00",
  "timezone": "Asia/Kolkata",
  "retry_attempts": 2
}

# Add contacts
POST /api/v1/campaigns/:id/contacts
{ "contact_ids": ["uuid1", "uuid2"] }

# Start campaign
POST /api/v1/campaigns/:id/start

# Pause campaign
POST /api/v1/campaigns/:id/pause
```

### Analytics

```bash
# Dashboard overview
GET /api/v1/analytics/overview

# Call analytics (last 7 days by default)
GET /api/v1/analytics/calls?days=30

# Agent performance
GET /api/v1/analytics/agents/:id
```

---

## 🔗 CRM Integrations

### Zoho CRM

1. Create OAuth app at [api-console.zoho.in](https://api-console.zoho.in)
2. Set redirect URI to `https://your-domain/oauth/zoho/callback`
3. Add credentials to `.env`
4. Connect via Dashboard → Integrations → Zoho → Connect

**What syncs:**
- Creates/updates Lead on call completion
- Logs Call Activity with duration, direction, outcome
- Adds call summary as note

### Bitrix24

1. Create Inbound Webhook in Bitrix24 admin
2. Add webhook URL to `.env`

**What syncs:**
- Creates/updates Lead
- Creates Activity (Call type) with full details

### Salesforce

1. Create Connected App in Salesforce Setup
2. Add credentials to `.env`

**What syncs:**
- Creates/updates Lead
- Creates Task (Call type) linked to Lead

### HubSpot

1. Create Private App token in HubSpot
2. Configure in agent's CRM settings

**What syncs:**
- Creates/updates Contact
- Creates Engagement (Call type)

---

## 🌍 Language Support

| Language | Code | STT Provider | TTS Provider |
|---|---|---|---|
| English (India) | `en-IN` | Deepgram Nova-2 | ElevenLabs / Azure Neerja |
| Hindi | `hi-IN` | Sarvam AI | Sarvam (Meera) / Azure Swara |
| Tamil | `ta-IN` | Sarvam AI | Sarvam (Pavithra) / Azure Pallavi |
| Telugu | `te-IN` | Sarvam AI | Sarvam (Mahi) / Azure Mohan |
| Kannada | `kn-IN` | Sarvam AI | Sarvam (Abhilasha) / Azure Sapna |
| Malayalam | `ml-IN` | Sarvam AI | Azure Midhun |
| Marathi | `mr-IN` | Sarvam AI | Azure Aarohi |
| Gujarati | `gu-IN` | Sarvam AI | Azure Dhwani |
| Punjabi | `pa-IN` | Sarvam AI | Azure — |
| Bengali | `bn-IN` | Sarvam AI | Azure — |

**Auto Language Switching**: When `auto_detect_language: true`, the agent detects mid-call language changes and switches TTS voice accordingly. A Hindi-first caller can switch to English and back seamlessly.

---

## 🎤 Voice Cloning

Voice cloning uses ElevenLabs' professional voice cloning API.

### Requirements
- 3–10 audio samples
- Each sample: 30 seconds to 3 minutes
- Total audio: at least 3 minutes recommended
- Clean recording (no background noise)
- Natural speech (not reading monotonously)
- Supported formats: MP3, WAV, M4A, OGG

### Process

```
1. Dashboard → Agents → Your Agent → Clone Voice
2. Upload audio files
3. Click "Start Voice Cloning"
4. Background job (VoiceCloneWorker) processes samples via ElevenLabs API
5. Status updates: pending → processing → ready
6. Click "Use This Voice" to assign cloned voice to agent
7. All future calls use the cloned voice
```

Cloning typically completes in 1–5 minutes.

---

## 🐳 Deployment

### Docker Compose (Recommended for VPS)

```bash
# 1. Clone repo on server
git clone https://github.com/your-org/ai-voice-agent.git
cd ai_voice_agent

# 2. Set up environment
cp .env.example .env
nano .env   # Fill in all values

# 3. Generate secret key
docker run --rm hexpm/elixir:1.15.7-erlang-26.1-debian-bookworm-20231009 \
  mix phx.gen.secret
# Add output to SECRET_KEY_BASE in .env

# 4. Build and start
docker-compose up -d

# 5. Run migrations
docker-compose exec app bin/ai_voice_agent eval "AiVoiceAgent.Release.migrate()"

# 6. Run seeds (optional)
docker-compose exec app bin/ai_voice_agent eval "AiVoiceAgent.Release.seed()"
```

### Environment Variables for Production

```bash
# Required in production
SECRET_KEY_BASE=<64+ char secret>    # mix phx.gen.secret
GUARDIAN_SECRET_KEY=<secret>
DATABASE_URL=postgresql://...
REDIS_URL=redis://...
PHX_HOST=your-domain.com
PORT=4000

# All API keys from .env.example
```

### Nginx Configuration

```nginx
server {
    listen 443 ssl;
    server_name your-domain.com;

    location / {
        proxy_pass http://app:4000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_read_timeout 86400;   # Important for WebSocket connections
    }
}
```

The `proxy_read_timeout 86400` is critical — WebSocket connections for active calls must not be timed out by Nginx.

---

## 📈 Scaling

### Horizontal Scaling

Phoenix + Elixir supports multi-node clustering out of the box:

1. Enable `dns_cluster` in `application.ex` (already configured)
2. Set `DNS_CLUSTER_QUERY=ai-voice-agent.your-namespace.svc.cluster.local`
3. Deploy multiple instances — PubSub events propagate across nodes automatically

### Vertical Scaling Guidelines

| Component | Recommendation |
|---|---|
| App server | 2–4 vCPU, 4–8 GB RAM handles ~200 concurrent calls |
| PostgreSQL | Standard tier, add read replicas for analytics |
| Redis | 1–2 GB RAM sufficient for session storage |
| Oban queues | Increase `campaigns: N` to match desired concurrent dials |

### Twilio Concurrency

Configure in Twilio Console:
- **Media Streams**: Unlimited (per account limit)
- **Concurrent calls**: Based on your Twilio plan (default 5, contact Twilio to increase)

---

## 🔐 Security

- **Twilio signatures**: All Twilio webhooks validate `X-Twilio-Signature` (bypass disabled in dev)
- **JWT auth**: API routes protected by Guardian JWT tokens
- **API keys**: Hashed in DB, only prefix stored in plaintext
- **HTTPS enforced**: All Twilio webhooks require HTTPS (ngrok provides this in dev)
- **Rate limiting**: Phoenix rate limiter on API routes
- **SQL injection**: Ecto parameterized queries throughout

---

## 🐛 Troubleshooting

### "No agent found for number"
Assign a Twilio phone number to an agent in Dashboard → Agents → Your Agent → Settings → Phone Number.

### Call connects but no audio
1. Check ElevenLabs API key is valid
2. Verify `DEEPGRAM_API_KEY` is set
3. Check logs: `docker-compose logs app -f | grep -i "tts\|stt\|pipeline"`

### Hindi not working
1. Verify `SARVAM_API_KEY` is set
2. Agent must have `primary_language: "hi-IN"` or `auto_detect_language: true`
3. Check Sarvam API quota at dashboard.sarvam.ai

### CRM sync not working
1. Check `crm_integration` is set on the agent
2. Verify OAuth tokens haven't expired (re-connect via Dashboard → Integrations)
3. Check Oban job status: Dashboard → Settings → Job Monitor (`/dev/dashboard`)

### High latency
- Target latency: < 1.5s for English, < 2s for Indic languages
- If higher: check Deepgram/Sarvam latency in logs
- Consider using `gpt-4o-mini` instead of `gpt-4o` for faster LLM responses
- Use Azure Speech in same region as your server (centralindia for India deployment)

---

## 📄 License

MIT License — see LICENSE file.

---

## 🤝 Contributing

1. Fork the repo
2. Create feature branch: `git checkout -b feature/your-feature`
3. Commit changes: `git commit -m 'Add your feature'`
4. Push: `git push origin feature/your-feature`
5. Open a Pull Request

---

*Built with ❤️ using Elixir + Phoenix Framework*
