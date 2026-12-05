FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        binutils-arm-none-eabi \
        build-essential \
        ca-certificates \
        curl \
        file \
        gcc-arm-none-eabi \
        gdb-multiarch \
        git \
        libnewlib-arm-none-eabi \
        libpng-dev \
        mgba-sdl \
        perl \
        pkg-config \
        python3 \
        python3-dev \
        python3-pip \
        python3-venv \
        unzip \
        xauth \
        xvfb \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

COPY infra/python/requirements-analysis.txt /tmp/requirements-analysis.txt

RUN python3 -m venv /opt/pokefirered-venv \
    && /opt/pokefirered-venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/pokefirered-venv/bin/pip install --no-cache-dir -r /tmp/requirements-analysis.txt \
    && rm /tmp/requirements-analysis.txt

ENV PATH="/opt/pokefirered-venv/bin:/usr/games:${PATH}"

WORKDIR /workspace

CMD ["bash"]
