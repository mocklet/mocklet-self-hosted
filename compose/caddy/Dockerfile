FROM caddy:2-builder AS builder
ARG CADDY_DNS_MODULE=github.com/caddy-dns/cloudflare
RUN xcaddy build --with "${CADDY_DNS_MODULE}"

FROM caddy:2-alpine
COPY --from=builder /usr/bin/caddy /usr/bin/caddy
