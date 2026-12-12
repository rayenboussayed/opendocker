ARG NODE_TAG=slim
ARG DOCKER_CLI_TAG=29-cli
FROM docker:${DOCKER_CLI_TAG} AS docker-cli

FROM platformatic/node-caged:${NODE_TAG}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ARG DEBIAN_FRONTEND=noninteractive
ARG PACKAGES="bash-completion less nano vim-tiny jq yq ripgrep fd-find tree file zip unzip bzip2 ffmpeg \
  procps htop lsof iputils-ping bind9-dnsutils netcat-openbsd sqlite3 make gh"
ARG NPM_PACKAGES= PIP_PACKAGES=
ARG SKILLS_REF=main

RUN apt-get update && apt-get install -y --no-install-recommends \
      curl git git-lfs openssh-client socat tini util-linux \
      python3 python3-pip python3-dev python3-venv python-is-python3 ${PACKAGES} \
      ca-certificates pkg-config build-essential \
      yasm nasm ffmpeg libx264-dev libx265-dev libopus-dev libclang-dev clang ninja-build libvpx-dev libasound2-dev \
      chromium chromium-common chromium-driver chromium-sandbox chromium-shell chromium-headless-shell chromium-l10n \
      fonts-liberation libgl1-mesa-dri \
  && rm -rf /var/lib/apt/lists/* \
  && git lfs install --system --skip-repo \
  && ln -s /usr/bin/fdfind /usr/local/bin/fd \
  && chromium --version \
  && chromedriver --version

ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --component rustfmt,clippy \
  && rm -rf "${RUSTUP_HOME}/toolchains/stable-*/share/doc"

RUN cargo install --locked cargo-fframes \
  && command -v cargo-fframes

RUN npm i -g npm@latest \
  && npm install -g --dangerously-allow-all-scripts "@opencode/cli@latest" "@el4cteo/fast-anything@latest" "@opencode/browse@latest" ${NPM_PACKAGES} \
  && rm -rf "$(npm root -g)/@opencode/cli/node_modules" \
  && python3 -m pip install --break-system-packages --no-cache-dir --upgrade --ignore-installed pip \
  && if [ -n "${PIP_PACKAGES}" ]; then pip install --break-system-packages --no-cache-dir ${PIP_PACKAGES}; fi \
  && npm cache clean --force \
  && fast-anything --version \
  && fast-anything doctor \
  && browse --version \
  && command -v cargo-fframes

RUN mkdir -p /opt/opencode-base-skills/find-skills /opt/opencode-base-skills/fframes-video/references \
  && curl -fsSL --retry 3 \
       "https://raw.githubusercontent.com/vercel-labs/skills/${SKILLS_REF}/skills/find-skills/SKILL.md" \
       -o /opt/opencode-base-skills/find-skills/SKILL.md \
  && for f in SKILL.md; do \
       curl -fsSL --retry 3 "https://raw.githubusercontent.com/dmtrKovalenko/fframes/main/skills/fframes-video/$f" -o "/opt/opencode-base-skills/fframes-video/$f"; \
     done \
  && for f in 3d.md api.md audio.md captions.md design.md; do \
       curl -fsSL --retry 3 "https://raw.githubusercontent.com/dmtrKovalenko/fframes/main/skills/fframes-video/references/$f" -o "/opt/opencode-base-skills/fframes-video/references/$f"; \
     done \
  && chmod -R a+rX /opt/opencode-base-skills \
  && useradd -m -u 1000 -U -s /bin/bash opencode \
  && mkdir -p /home/opencode/{.ssh,.config/opencode/skills,.local/share/opencode,.local/bin,.cache,workspace} \
  && chmod 700 /home/opencode/.ssh \
  && mkdir -p /etc/opencode && chmod 755 /etc/opencode \
  && chown -R opencode:opencode /home/opencode "${RUSTUP_HOME}" "${CARGO_HOME}" \
  && mkdir -p /tmp/opencode && chown opencode:opencode /tmp/opencode \
  && for t in cargo rustc rustup rustfmt cargo-fmt cargo-clippy clippy-driver; do ln -sf "${CARGO_HOME}/bin/$t" /usr/local/bin/$t; done

COPY --chmod=0644 ssh_known_hosts /etc/ssh/ssh_known_hosts
COPY --chmod=0644 ssh_config /etc/ssh/ssh_config.d/50-opencode.conf
COPY --chmod=0644 AGENTS.md opencode.jsonc /etc/opencode/
RUN test -s /etc/opencode/AGENTS.md && test -s /etc/opencode/opencode.jsonc
COPY --chmod=0755 entrypoint.sh /usr/local/bin/opencode-entrypoint.sh
COPY --from=docker-cli --chmod=0755 /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker-cli --chmod=0755 /usr/local/libexec/docker/cli-plugins/ /usr/local/libexec/docker/cli-plugins/

ENV LANG=C.UTF-8 \
    OPENCODE_DISABLE_AUTOUPDATE=1 \
    NPM_CONFIG_PREFIX=/home/opencode/.local \
    NPM_CONFIG_DANGEROUSLY_ALLOW_ALL_SCRIPTS=true \
    PIP_BREAK_SYSTEM_PACKAGES=1 \
    PATH=/usr/local/cargo/bin:/home/opencode/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

WORKDIR /home/opencode/workspace
EXPOSE 4000
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s \
  CMD curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:4000/api/info | grep -qE "^(200|401)$"
ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/usr/local/bin/opencode-entrypoint.sh"]
CMD ["opencode", "serve", "--hostname", "0.0.0.0", "--port", "4000"]
