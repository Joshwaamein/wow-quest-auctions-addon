FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends 'lua5.1=5.1.5-*' 'lua-check=1.2.0-*' \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
CMD ["sh", "-c", "luacheck . && lua5.1 tests/run.lua"]
