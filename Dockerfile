# syntax=docker/dockerfile:1.6
ARG FEDORA_VERSION=40

# Base environment aligned with Bazzite's Fedora roots
FROM fedora:${FEDORA_VERSION} AS base

LABEL org.opencontainers.image.title="zbox cartridge system" \
      org.opencontainers.image.source="https://example.invalid/zbox" \
      org.opencontainers.image.description="Reproducible env for cartridge scanner/launcher development and tests"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=on \
    PIP_NO_CACHE_DIR=on

RUN dnf -y update && \
    dnf -y install \
      python3 python3-pip python3-virtualenv \
      git sudo findutils diffutils \
      udev systemd-udev inotify-tools usbutils util-linux \
      which && \
    dnf clean all && rm -rf /var/cache/dnf

# Non-root user for dev/test parity
RUN useradd -m -u 1000 zbox && \
    echo "zbox ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers.d/zbox
WORKDIR /workspace
USER zbox

# Dev image: copies repo and installs Python deps when present
FROM base AS dev
WORKDIR /workspace
COPY --chown=zbox:zbox . .
RUN if [ -f requirements.txt ]; then pip install -r requirements.txt; fi && \
    if [ -f requirements-dev.txt ]; then pip install -r requirements-dev.txt; fi
CMD ["bash"]

# Integration test target: use when running udev/systemd-adjacent tests
FROM dev AS integration-test
ENV INTEGRATION_TESTS=1
# Keep default command interactive; override with test runner, e.g.:
# docker run --rm --privileged zbox:integration-test pytest -m integration
CMD ["bash"]
