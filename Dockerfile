# ── Build stage ──────────────────────────────────────────────────────────────
FROM hexpm/elixir:1.15.7-erlang-26.1-debian-bookworm-20231009 AS builder

RUN apt-get update -y && apt-get install -y build-essential git nodejs npm \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

WORKDIR /app

# Install hex + rebar
RUN mix local.hex --force && mix local.rebar --force

# Set build env
ENV MIX_ENV=prod

# Copy mix files first for dependency caching
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod
RUN mix deps.compile

# Copy config files
COPY config config

# Copy assets and compile
COPY assets assets
COPY priv priv
RUN mix assets.deploy

# Copy source
COPY lib lib

# Compile and create release
RUN mix compile
RUN mix release

# ── Runtime stage ─────────────────────────────────────────────────────────────
FROM debian:bookworm-slim AS runner

RUN apt-get update -y && apt-get install -y libstdc++6 openssl libncurses5 locales ca-certificates ffmpeg \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

# ffmpeg is needed for audio format conversion (MP3 → μ-law)

RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8

WORKDIR /app

RUN useradd -r -s /bin/false appuser
COPY --from=builder --chown=appuser:appuser /app/_build/prod/rel/ai_voice_agent ./

USER appuser

EXPOSE 4000

ENV PHX_SERVER=true

ENTRYPOINT ["/app/bin/ai_voice_agent"]
CMD ["start"]
