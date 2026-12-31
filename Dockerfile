FROM debian:trixie-slim AS build
ARG BLOOD=0.0.28
ARG TARGETARCH
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates clang curl git lld musl-dev
RUN set -eu; \
    case "$TARGETARCH" in amd64) arch=x86_64 ;; *) arch=$TARGETARCH ;; esac; \
    cd /tmp; base="https://github.com/anomalyco/blood/releases/download/v$BLOOD"; pkg="blood-$BLOOD-linux-$arch.tar.gz"; \
    curl -fsSLO --retry 3 "$base/$pkg"; curl -fsSLO --retry 3 "$base/SHA256SUMS.txt"; \
    grep " \*\?$pkg\$" SHA256SUMS.txt | sha256sum -c -; \
    mkdir -p "/root/.blood/toolchains/v$BLOOD"; tar xzf "$pkg" -C "/root/.blood/toolchains/v$BLOOD"
WORKDIR /src
COPY . .
RUN set -eu; \
    case "$TARGETARCH" in amd64) target=x86_64; export BLOOD_CPU=x86-64-v2 ;; arm64) target=aarch64; export BLOOD_CPU=generic ;; esac; \
    bash scripts/blood.sh build restorecheck.main --release --target "$target-unknown-linux-musl" -o /restorecheck; \
    /restorecheck --version

FROM scratch AS binary
COPY --from=build /restorecheck /restorecheck

FROM alpine:3.23
LABEL org.opencontainers.image.source="https://github.com/Nikoxx99/restorecheck" \
      org.opencontainers.image.description="Restores your latest database backup every night and tells you if it works" \
      org.opencontainers.image.licenses="MIT"
RUN apk add --no-cache ca-certificates curl docker-cli gzip tar tini tzdata zstd
COPY --from=build /restorecheck /usr/local/bin/restorecheck
# ci-audit: ignore D9 the Docker socket belongs to root on the host, so any other user could not use it
ENTRYPOINT ["tini", "--", "restorecheck"]
CMD ["serve"]
