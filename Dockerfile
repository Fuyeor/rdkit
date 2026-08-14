FROM ubuntu:22.04 AS builder

ARG DEBIAN_FRONTEND=noninteractive
ARG VERSION=2026.03.5

ENV RDKIT_VERSION=${VERSION}
ENV BOOST_VERSION=1.81.0
ENV CMAKE_BUILD_PARALLEL_LEVEL=2
ENV WORK_ROOT=/work
ENV DIST_DIR=/dist

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    cmake \
    curl \
    libbz2-dev \
    libeigen3-dev \
    libfreetype6-dev \
    liblzma-dev \
    libpixman-1-dev \
    libzstd-dev \
    ninja-build \
    patchelf \
    pkg-config \
    zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

COPY build.sh /usr/local/src/build.sh
RUN chmod +x /usr/local/src/build.sh && \
    /usr/local/src/build.sh "${VERSION}"

FROM scratch AS artifact
COPY --from=builder /dist /
