FROM quay.io/fedora/fedora-minimal:45

ARG USER_NAME='devcon'
ARG USER_ID='1000'

ARG GROUP_NAME='devcon'
ARG GROUP_ID='1000'

ARG USER_HOME="/home/${USER_NAME}"

RUN --mount=type=tmpfs,target='/tmp' \
    --mount=type=tmpfs,target='/var/tmp' \
    --mount=type=tmpfs,target='/var/cache' <<EOF
  set -euo pipefail

  # Install packages
  jdk_version=25
  echo "%_netsharedpath /usr/lib/jvm/java-${jdk_version}-openjdk/generated_sources:/usr/lib/jvm/java-${jdk_version}-openjdk/full_sources" > '/etc/rpm/macros.custom'

  microdnf upgrade --assumeyes --setopt=install_weak_deps=0
  microdnf install --assumeyes --setopt=install_weak_deps=0 \
    bat \
    cargo-deny \
    ccache \
    clang \
    cmake \
    diff \
    fd-find \
    file \
    fish \
    fontconfig-devel \
    freetype-devel \
    git \
    glibc-all-langpacks \
    gnupg2 \
    gzip \
    java-${jdk_version}-openjdk-headless \
    java-${jdk_version}-openjdk-src \
    jq \
    libglvnd-devel \
    lld \
    lldb \
    mesa-libGLU \
    postgresql \
    postgresql-devel \
    python \
    ripgrep \
    tar \
    tree \
    unzip \
    vim \
    wayland-devel \
    which \
    xz \
    zip
  microdnf clean all
  rm '/etc/rpm/macros.custom'

  # Disable root account

  passwd --delete root
  usermod --expiredate 1 root

  # Set up user account

  mkdir --parents --verbose "${USER_HOME}"
  chown --recursive --verbose "${USER_ID}:${GROUP_ID}" "${USER_HOME}"
  groupadd --gid "${GROUP_ID}" "${GROUP_NAME}"
  useradd --uid "${USER_ID}" --gid "${GROUP_ID}" --home "${USER_HOME}" "${USER_NAME}"

  # Install code-server

  version="$(curl --proto '=https' --silent --fail 'https://api.github.com/repos/coder/code-server/releases/latest' | jq --raw-output '.tag_name' | sed 's|^v||')"
  rpm --install --nosignature --verbose "https://github.com/coder/code-server/releases/download/v${version}/code-server-${version}-amd64.rpm"

  for font in \
    'FiraCode-Medium' \
    'FiraCode-Light' \
    'FiraCode-SemiBold' \
    'FiraCode-Regular' \
    'SourceCodePro-BlackIt.otf' \
    'SourceCodePro-Black.otf' \
    'SourceCodePro-BoldIt.otf' \
    'SourceCodePro-Bold.otf' \
    'SourceCodePro-ExtraLightIt.otf' \
    'SourceCodePro-ExtraLight.otf' \
    'SourceCodePro-It.otf' \
    'SourceCodePro-LightIt.otf' \
    'SourceCodePro-Light.otf' \
    'SourceCodePro-MediumIt.otf' \
    'SourceCodePro-Medium.otf' \
    'SourceCodePro-Regular.otf' \
    'SourceCodePro-SemiboldIt.otf' \
    'SourceCodePro-Semibold.otf'
  do
    sed -i \
      "s|</head>|	<link rel=\"preload\" href=\"/static/out/media/fonts/${font}.woff2\" as=\"font\" type=\"font/woff2\" crossorigin=\"anonymous\">\n	</head>|g" \
      /usr/lib/code-server/lib/vscode/out/vs/code/browser/workbench/workbench.html
  done

  sed -i \
    's|</head>|	<link rel="stylesheet" type="text/css" href="/static/out/media/css/fonts.css">\n	</head>|g' \
    /usr/lib/code-server/lib/vscode/out/vs/code/browser/workbench/workbench.html

  extensions_dir='/usr/lib/code-server/lib/vscode/extensions'

  version="$(curl --proto '=https' --silent --fail 'https://api.github.com/repos/lampepfl/atc/releases/latest' | jq --raw-output '.tag_name')"
  curl --proto '=https' --fail --location --max-redirs 1 "https://github.com/lampepfl/atc/releases/download/${version}/atc-vscode-${version}.vsix" -o '/tmp/atc.vsix'

  for extension in \
    '/tmp/atc.vsix' \
    'google.arb-editor' \
    'llvm-vs-code-extensions.lldb-dap' \
    'llvm-vs-code-extensions.vscode-clangd' \
    'ms-python.debugpy' \
    'ms-python.python' \
    'ms-python.vscode-python-envs' \
    'ms-sarifvscode.sarif-viewer' \
    'ms-vscode.live-server' \
    'mtxr.sqltools' \
    'mtxr.sqltools-driver-pg' \
    'mtxr.sqltools-driver-sqlite' \
    'opentofu.vscode-opentofu' \
    'pkief.material-icon-theme' \
    'meta.pyrefly' \
    'redhat.vscode-yaml' \
    'rust-lang.rust-analyzer' \
    'santoso-wijaya.helios-selene' \
    'scalameta.metals' \
    'tombi-toml.tombi' \
    'vscode-icons-team.vscode-icons' \
    'vscodevim.vim'
  do
    code-server --extensions-dir "${extensions_dir}" --install-extension "${extension}"
  done

  rm '/tmp/atc.vsix'

  chmod --recursive u=rwX,go=rX "${extensions_dir}"
  chown "${USER_NAME}:${GROUP_NAME}" "$(fd 'pkief.material-icon-theme' "${extensions_dir}")dist/material-icons.json"

  for extension in 'llvm-vs-code-extensions.lldb-dap' 'ms-python.debugpy'; do
    file="$(fd "${extension}" "${extensions_dir}").noConfigDebugAdapterEndpoints"
    touch "${file}"
    chown "${USER_NAME}:${GROUP_NAME}" "${file}"
  done

  rm --recursive '/root/.config/code-server'

  # Prepare tool directories

  mkdir --parent '/opt/'{atc,flutter,rust}
  chown --recursive "${USER_NAME}:${USER_NAME}" '/opt/'{atc,flutter}

  # Install Rust toolchain

  export GNUPGHOME="$(mktemp --directory)"
  gpg --batch --keyserver 'hkps://keyserver.ubuntu.com' --recv-keys '85AB96E6FA1BE5FE'
  gpg --batch --fingerprint '85AB96E6FA1BE5FE'
  version="$(curl --silent --fail 'https://api.github.com/repos/rust-lang/rust/releases/latest' | jq --raw-output '.tag_name' | sed 's|^v||')"

  url="https://static.rust-lang.org/dist/rust-${version}-x86_64-unknown-linux-gnu.tar.xz"
  echo "Retrieving ${url}.asc"
  curl --proto '=https' --fail "${url}.asc" --output '/tmp/rust.tar.xz.asc'
  echo "Retrieving ${url}"
  curl --proto '=https' --fail "${url}" --output '/tmp/rust.tar.xz'
  gpg --batch --verify '/tmp/rust.tar.xz.asc' '/tmp/rust.tar.xz'
  mkdir '/tmp/rust'
  tar --extract --strip-components 1 --file '/tmp/rust.tar.xz' --directory '/tmp/rust'
  /tmp/rust/install.sh \
    --components='rustc,rust-std-x86_64-unknown-linux-gnu,cargo,rustfmt-preview,clippy-preview' \
    --prefix='/opt/rust'
  rm --recursive /tmp/rust*

  url="https://static.rust-lang.org/dist/rust-src-${version}.tar.xz"
  echo "Retrieving ${url}.asc"
  curl --proto '=https' --fail "${url}.asc" --output '/tmp/rust-src.tar.xz.asc'
  echo "Retrieving ${url}"
  curl --proto '=https' --fail "${url}" --output '/tmp/rust-src.tar.xz'
  gpg --batch --verify '/tmp/rust-src.tar.xz.asc' '/tmp/rust-src.tar.xz'
  mkdir '/tmp/rust-src'
  tar --extract --strip-components 1 --file '/tmp/rust-src.tar.xz' --directory '/tmp/rust-src'
  /tmp/rust-src/install.sh --prefix='/opt/rust'
  rm --recursive /tmp/rust*

  rm --recursive "$GNUPGHOME"
  unset GNUPGHOME
EOF

COPY 'code-server/fonts' '/usr/lib/code-server/lib/vscode/out/media/fonts/'
COPY 'code-server/css' '/usr/lib/code-server/lib/vscode/out/media/css/'
COPY 'bin' '/usr/local/bin/'

USER "${USER_NAME}"

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PATH="${PATH}:/opt/flutter/bin:/opt/rust/bin:/opt/atc/bin:${USER_HOME}/.cargo/bin:${USER_HOME}/.local/bin" \
    HOME="${USER_HOME}" \
    RUSTUP_TOOLCHAIN='/opt/rust' \
    ATC_INSTALL_DIR='/opt/atc/bin' \
    ATC_CACHE_DIR='/opt/atc/jars' \
    ATC_CHECK_UPDATES=0

WORKDIR "${HOME}"

RUN --mount=type=tmpfs,target='/tmp' \
    --mount=type=tmpfs,target='/var/tmp' \
    --mount=type=tmpfs,target='/var/cache' <<EOF
  set -euo pipefail

  # Install Flutter
  git clone https://github.com/flutter/flutter.git --branch stable --depth 1 '/opt/flutter'
  dart --disable-analytics
  flutter precache

  mkdir "${HOME}/.config/git"

  # Install ATC
  curl --proto '=https' --fail --location --max-redirs 1 'https://raw.githubusercontent.com/lampepfl/atc/refs/heads/main/atc' -o '/tmp/atc'
  chmod +x '/tmp/atc'
  /tmp/atc setup
  atc rebuild-cache
EOF

COPY --chown="${USER_ID}:${GROUP_ID}" 'fish' "${HOME}/.config/fish/"
COPY --chown="${USER_ID}:${GROUP_ID}" 'code-server/config.yaml' "${HOME}/.config/code-server/"
COPY --chown="${USER_ID}:${GROUP_ID}" 'code-server/settings.json' "${HOME}/.local/share/code-server/User/"
COPY --chown="${USER_ID}:${GROUP_ID}" 'atc' "${HOME}/.atc/"

LABEL io.containers.capabilities=""

ENTRYPOINT ["entrypoint"]

STOPSIGNAL SIGINT
