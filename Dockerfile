FROM hexpm/elixir:1.18.4-erlang-27.3.4.6-debian-bookworm-20260610-slim@sha256:cb6ea1d91e0e2411a48ead164da64812d2c2a7cae51d719c52b4c0292f6e5d3d AS builder
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /src
ENV MIX_ENV=prod LANG=C.UTF-8
RUN mix local.hex --force && mix local.rebar --force
COPY mix.exs mix.lock ./
COPY config/config.exs config/
RUN mix deps.get --only prod --check-locked && mix deps.compile
COPY lib lib
COPY priv priv
COPY config/runtime.exs config/
RUN mix compile --warnings-as-errors && mix release

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates gosu libncurses6 libstdc++6 openssl \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV LANG=C.UTF-8 HOME=/tmp RELEASE_TMP=/tmp/loom
COPY --from=builder /src/_build/prod/rel/loom ./
COPY docker/start.sh /app/start.sh
ENTRYPOINT ["/bin/sh", "/app/start.sh"]
