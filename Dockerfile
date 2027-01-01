FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive \
    DEBCONF_FRONTEND=noninteractive \
    DEBCONF_NONINTERACTIVE_SEEN=true \
    TERM=xterm \
    TINI_SUBREAPER=1

# 1. Install paket sistem + build tools (untuk node-pty) + Node.js 24.14+ LTS
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    libterm-readline-gnu-perl \
    sudo \
    curl \
    wget \
    tar \
    gzip \
    unzip \
    ca-certificates \
    gnupg \
    git \
    python3 \
    make \
    g++ \
    iproute2 \
    iputils-ping \
    net-tools \
    dnsutils \
    procps \
    vim-tiny \
    openssh-server \
    tini && \
    curl -fsSL https://deb.nodesource.com/setup_24.x | bash - && \
    apt-get install -y -qq --no-install-recommends nodejs && \
    npm install -g @openchamber/web && \
    npm cache clean --force && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

# 2. Install Caddy static binary
RUN ARCH=$(uname -m) && [ "$ARCH" = "x86_64" ] && C_ARCH="amd64" || C_ARCH="arm64" && \
    curl -fsSL "https://caddyserver.com/api/download?os=linux&arch=${C_ARCH}" -o /usr/local/bin/caddy && \
    chmod 755 /usr/local/bin/caddy

# 3. Install OpenCode v2
RUN curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path && \
    cp /root/.opencode/bin/opencode /usr/local/bin/opencode && \
    cp /root/.opencode/bin/opencode2 /usr/local/bin/opencode2 && \
    chmod 755 /usr/local/bin/opencode /usr/local/bin/opencode2 && \
    rm -rf /root/.opencode

# 4. Install Tailscale
RUN curl -fsSL https://tailscale.com/install.sh | sh && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

# 5. Setup user rx (HOME=/data) & helper reboot
RUN mkdir -p /data /etc/caddy /run/sshd /var/run/tailscale && \
    useradd -M -d /data -s /bin/bash -G sudo rx && \
    echo "rx ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/rx && \
    chmod 0440 /etc/sudoers.d/rx && \
    printf '#!/bin/sh\nkill 1 2>/dev/null || pkill -f "tail -f /dev/null"\n' > /usr/local/bin/reboot && \
    chmod 755 /usr/local/bin/reboot

COPY start.sh /usr/local/bin/start.sh
RUN chmod 755 /usr/local/bin/start.sh

EXPOSE 7681 22
CMD ["/usr/local/bin/start.sh"]
