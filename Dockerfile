# syntax=docker/dockerfile:1

ARG LDC_VERSION=1.43.0

FROM debian:12-slim AS builder

ARG LDC_VERSION

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        cmake \
        curl \
        g++ \
        gcc \
        libcurl4-openssl-dev \
        make \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    arch="$(uname -m)"; \
    case "${arch}" in \
        x86_64) sha256="35805db60f47fd1a162b2035da84d96beec37e6d1e7b1edf60498a90acfaedce" ;; \
        aarch64) sha256="f2b24edc254d4b9944234f641de3c4b3a36d5752639ec30cb2bbe122931b2283" ;; \
        *) echo "Unsupported architecture: ${arch}" >&2; exit 1 ;; \
    esac; \
    url="https://github.com/ldc-developers/ldc/releases/download/v${LDC_VERSION}/ldc2-${LDC_VERSION}-linux-${arch}.tar.xz"; \
    curl -fsSL "${url}" -o /tmp/ldc2.tar.xz; \
    echo "${sha256}  /tmp/ldc2.tar.xz" | sha256sum -c -; \
    mkdir -p /opt/ldc2; \
    tar -xJf /tmp/ldc2.tar.xz -C /opt/ldc2 --strip-components=1; \
    rm -f /tmp/ldc2.tar.xz

ENV PATH="/opt/ldc2/bin:${PATH}"

WORKDIR /src

COPY dub.json dub.selections.json VERSION LICENSE THIRD_PARTY_NOTICES.md ./
COPY source ./source
COPY third_party ./third_party
COPY warc-reader ./warc-reader
COPY parquet-d ./parquet-d

RUN dub build --compiler=ldc2 --build=release

RUN set -eux; \
    mkdir -p /staging/doc/scrubbed; \
    install -m 0644 LICENSE /staging/doc/scrubbed/LICENSE; \
    install -m 0644 THIRD_PARTY_NOTICES.md /staging/doc/scrubbed/THIRD_PARTY_NOTICES.md; \
    find third_party parquet-d/third_party -type f \( \
        -name 'LICENSE' -o -name 'LICENSE.txt' \
        -o -name 'NOTICE' -o -name 'NOTICE.txt' \
        -o -name 'README.md' -o -name '*-LICENSE.txt' \
        -o -name 'Apache-2.0.txt' \
    \) -exec sh -c 'for f; do install -D -m 0644 "$f" "/staging/doc/scrubbed/$f"; done' _ {} +

FROM debian:12-slim AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        libcurl4 \
        zlib1g \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /src/scrubbed /usr/local/bin/scrubbed
COPY --from=builder /staging/doc/scrubbed/ /usr/share/doc/scrubbed/

USER 65532:65532

ENTRYPOINT ["scrubbed"]
