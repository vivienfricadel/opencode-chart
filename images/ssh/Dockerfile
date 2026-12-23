FROM debian:bookworm-slim
ARG OPENCODE_VERSION=2.6.7

# Install OpenSSH and utilities
RUN apt-get update \
 && apt-get install -y --no-install-recommends openssh-server openssh-client bash git ca-certificates curl tar libstdc++6 libgcc-s1 procps \
 && rm -rf /var/lib/apt/lists/*

# Install OpenCode CLI
RUN curl -fsSL "https://github.com/anomalyco/opencode/releases/download/v${OPENCODE_VERSION}/opencode-linux-x64.tar.gz" \
 | tar -xz -C /usr/local/bin \
 && chmod 0755 /usr/local/bin/opencode \
 && ln -sf opencode /usr/local/bin/opencode2

# Create non-root user (UID/GID 1000)
RUN groupadd -g 1000 opencode && useradd -u 1000 -g 1000 -d /home/opencode -s /bin/bash -M opencode
