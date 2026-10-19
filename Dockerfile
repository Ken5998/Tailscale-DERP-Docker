# syntax=docker/dockerfile:1.7

ARG TAILSCALE_VERSION=1.104.1
ARG GO_VERSION=1.27
ARG ALPINE_VERSION=3.22
ARG GO_CRYPTO_VERSION=v0.55.0
ARG GO_IMAGE_VERSION=v0.45.0
ARG GO_NET_VERSION=v0.60.0

FROM golang:${GO_VERSION}-alpine AS binaries-builder
ARG TAILSCALE_VERSION
ARG GO_CRYPTO_VERSION
ARG GO_IMAGE_VERSION
ARG GO_NET_VERSION

# Official Go images default to GOTOOLCHAIN=local. Allow Go to obtain the
# toolchain required by newer stable Tailscale releases automatically.
ENV GOTOOLCHAIN=auto

WORKDIR /build

# Build all three binaries from the same stable Tailscale source release. The
# security versions are minimums; keep newer dependencies required upstream.
RUN go mod init local/build && \
    go mod edit -require="golang.org/x/crypto@${GO_CRYPTO_VERSION}" && \
    go mod edit -require="golang.org/x/image@${GO_IMAGE_VERSION}" && \
    go mod edit -require="golang.org/x/net@${GO_NET_VERSION}" && \
    go get \
      "tailscale.com/cmd/tailscale@v${TAILSCALE_VERSION}" \
      "tailscale.com/cmd/tailscaled@v${TAILSCALE_VERSION}" \
      "tailscale.com/cmd/derper@v${TAILSCALE_VERSION}"

RUN set -eu; \
    mkdir -p /out; \
    for command in tailscale tailscaled derper; do \
      CGO_ENABLED=0 go build -trimpath \
        -ldflags="-X tailscale.com/version.longStamp=${TAILSCALE_VERSION} -X tailscale.com/version.shortStamp=${TAILSCALE_VERSION}" \
        -o "/out/${command}" "tailscale.com/cmd/${command}"; \
    done

FROM alpine:${ALPINE_VERSION} AS runtime
ARG TAILSCALE_VERSION

LABEL org.opencontainers.image.source="https://github.com/Ken5998/Tailscale-DERP-Docker" \
      org.opencontainers.image.description="A self-hosted Tailscale DERP server" \
      org.opencontainers.image.version="${TAILSCALE_VERSION}"

RUN apk upgrade --no-cache && \
    apk add --no-cache ca-certificates iproute2 iptables ip6tables && \
    rm /usr/sbin/iptables /usr/sbin/ip6tables && \
    ln -s /usr/sbin/iptables-legacy /usr/sbin/iptables && \
    ln -s /usr/sbin/ip6tables-legacy /usr/sbin/ip6tables

COPY --from=binaries-builder /out/ /usr/local/bin/
COPY --chmod=755 init.sh /usr/local/bin/derp-init

EXPOSE 80/tcp 443/tcp 3478/udp

ENTRYPOINT ["/usr/local/bin/derp-init"]
