FROM debian:trixie-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates clang curl libcurl4-openssl-dev libsqlite3-dev zlib1g-dev libtesseract-dev tesseract-ocr-eng \
    && rm -rf /var/lib/apt/lists/*

ARG TARGETARCH
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) sha=891edd28dd430925b1d22de0d73e731eb9a74d049bf16ee50244e970b94c00c3 ;; \
      arm64) sha=f63eb955fb6b896ef45e32cd0107a0a5377aefd90f275f3fb3ab3fcaef9a72e3 ;; \
      *) echo "Unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSL --retry 3 -o /tmp/odin.tar.gz \
      "https://github.com/odin-lang/Odin/releases/download/dev-2026-12a/odin-linux-${TARGETARCH}-dev-2026-12a-christmas.tar.gz"; \
    echo "$sha  /tmp/odin.tar.gz" | sha256sum -c -; \
    mkdir /opt/odin; \
    tar -xzf /tmp/odin.tar.gz -C /opt/odin --strip-components=1; \
    rm /tmp/odin.tar.gz
ENV PATH="/opt/odin:${PATH}"
RUN CC=clang sh /opt/odin/vendor/stb/src/build_stb.sh unix
WORKDIR /src
COPY *.odin ./
RUN odin test . -vet -out:/tmp/tests && odin build . -o:speed -out:/steam-guesser

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates libcurl4t64 libsqlite3-0 libtesseract5 tesseract-ocr-eng \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -o 10001 -g 10001 /data
COPY --from=build /steam-guesser /usr/local/bin/steam-guesser
USER 10001:10001
WORKDIR /data
ENTRYPOINT ["/usr/local/bin/steam-guesser"]
