#!/usr/bin/env bash
# Installs daoBase and daoTools from git, with a private Python env, into one folder.
#
# Usage: ./install.sh [options]     (./install.sh -h for details)

set -euo pipefail

DAO_BASE_URL_HTTPS="https://github.com/Durham-Adaptive-Optics/daoBase.git"
DAO_TOOLS_URL_HTTPS="https://github.com/Durham-Adaptive-Optics/daoTools.git"
DAO_BASE_URL_SSH="git@github.com:Durham-Adaptive-Optics/daoBase.git"
DAO_TOOLS_URL_SSH="git@github.com:Durham-Adaptive-Optics/daoTools.git"

usage() {
  cat <<'EOT'
Usage: install.sh [options]

Clones daoBase and daoTools from git, builds and installs them, and creates a
private conda env ("dao") into one folder:

  <prefix>/src/daoBase  <prefix>/src/daoTools   the git checkouts that were built
  <prefix>/DAOROOT                              the install (bin, lib, python, ...)
  <prefix>/DAODATA                              data and configuration
  <prefix>/conda                                micromamba + the env "dao"
  <prefix>/env.sh                               source it: everything is ready
  <prefix>/VERSION                              the exact commits installed

DAOROOT and DAODATA can be put elsewhere (asked, or --daoroot / --daodata).
Nothing else is touched (no sudo, no other conda), except your shell startup file
when you accept (asked, or --rc) to source env.sh in every new terminal.

Options:
  -h, --help              show this help and exit
  --prefix DIR            install folder (default: asked, proposed $DAO_INSTALL_PREFIX
                          or ~/daoInstall)
  --daoroot DIR           DAOROOT (default: asked, proposed <prefix>/DAOROOT)
  --daodata DIR           DAODATA (default: asked, proposed <prefix>/DAODATA)
  --rc                    add "source <prefix>/env.sh" to your shell startup file
                          (~/.bashrc, or ~/.zshrc for zsh) without asking
  --no-rc                 never touch the shell startup file (default with -y)
  --rc-file FILE          the startup file to use (default: from $SHELL)
  --dao-base-ref REF      daoBase version: a branch, a tag or a commit
                          (default: HEAD of the default branch)
  --dao-tools-ref REF     daoTools version, the same (default: HEAD)
  --dao-base-url URL      daoBase repository (default: the GitHub one, https)
  --dao-tools-url URL     daoTools repository (default: the GitHub one, https)
  --ssh                   clone the GitHub repositories over ssh (git@github.com:...)
  --no-cuda               build without GPU support even when CUDA is found
  -y, --yes               no questions: default answers (needs --prefix or
                          $DAO_INSTALL_PREFIX to install somewhere else than ~/daoInstall)

Re-running on an existing prefix updates it: the checkouts are fetched and moved
to the requested versions (refused if they have local changes), then rebuilt.

Examples:
  install.sh                                          # latest daoBase + daoTools
  install.sh --prefix ~/dao-1.2 --dao-base-ref v1.2 --dao-tools-ref v1.2
  install.sh --dao-tools-ref my-branch                # daoTools from a branch
  install.sh --dao-base-ref 25e6c9e                   # daoBase at a given commit

Then, in every new terminal:
  source <prefix>/env.sh
EOT
}

PREFIX_OPT=""
DAOROOT_OPT=""
DAODATA_OPT=""
RC_MODE=ask          # ask | yes | no
RC_FILE_OPT=""
BASE_REF=""
TOOLS_REF=""
BASE_URL=""
TOOLS_URL=""
USE_SSH=0
NO_CUDA=0
ASSUME_YES=0
ORIG_ARGS=("$@")
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)        usage; exit 0 ;;
    --prefix)         PREFIX_OPT="${2:?--prefix needs a folder}"; shift ;;
    --daoroot)        DAOROOT_OPT="${2:?--daoroot needs a folder}"; shift ;;
    --daodata)        DAODATA_OPT="${2:?--daodata needs a folder}"; shift ;;
    --rc)             RC_MODE=yes ;;
    --no-rc)          RC_MODE=no ;;
    --rc-file)        RC_FILE_OPT="${2:?--rc-file needs a file}"; shift ;;
    --dao-base-ref)   BASE_REF="${2:?--dao-base-ref needs a branch, tag or commit}"; shift ;;
    --dao-tools-ref)  TOOLS_REF="${2:?--dao-tools-ref needs a branch, tag or commit}"; shift ;;
    --dao-base-url)   BASE_URL="${2:?--dao-base-url needs a URL}"; shift ;;
    --dao-tools-url)  TOOLS_URL="${2:?--dao-tools-url needs a URL}"; shift ;;
    --ssh)            USE_SSH=1 ;;
    --no-cuda)        NO_CUDA=1 ;;
    -y|--yes)         ASSUME_YES=1 ;;
    *)                echo "install.sh: unknown option: $1 (try -h)" >&2; exit 2 ;;
  esac
  shift
done

# Run in a scrubbed environment: nothing from the shell we are started from (an active
# conda, another DAOROOT / DAODATA, PYTHONPATH, LD_LIBRARY_PATH, PKG_CONFIG_PATH ...) may
# leak into the build or into the new environment. Only what is needed to run (home,
# terminal, display, proxies, ssh agent for --ssh, the CUDA compiler location) is passed on.
if [[ "${DAO_INSTALL_CLEAN_ENV:-0}" != 1 ]]; then
  _keep=(HOME USER LOGNAME SHELL TERM TERMINFO TERMINFO_DIRS COLORTERM LANG LC_ALL LC_CTYPE DISPLAY XAUTHORITY
         WAYLAND_DISPLAY XDG_RUNTIME_DIR TMPDIR http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY
         SSL_CERT_FILE SSL_CERT_DIR SSH_AUTH_SOCK GIT_SSH_COMMAND DAO_INSTALL_PREFIX)
  _args=()
  for _v in "${_keep[@]}"; do
    [[ -n "${!_v:-}" ]] && _args+=("$_v=${!_v}")
  done
  # Homebrew (Apple silicon: /opt/homebrew, Intel: /usr/local) and MacPorts hold pkg-config, protoc, ...
  _path="/opt/homebrew/bin:/opt/homebrew/sbin:/opt/local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  _nvcc="$(command -v nvcc 2>/dev/null || true)"
  [[ -n "$_nvcc" ]] && _path="$_path:$(dirname "$_nvcc")"
  for _d in "$HOME/.cargo/bin"; do [[ -d "$_d" ]] && _path="$_path:$_d"; done   # daoShmTui (optional)
  exec env -i "${_args[@]}" PATH="$_path" DAO_INSTALL_CLEAN_ENV=1 bash "$0" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DAO_ENV_NAME=dao
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

WAF_VERSION="2.0.26"
WAF_URL="https://waf.io/waf-${WAF_VERSION}"

if [[ "$USE_SSH" == 1 ]]; then
  BASE_URL="${BASE_URL:-$DAO_BASE_URL_SSH}"
  TOOLS_URL="${TOOLS_URL:-$DAO_TOOLS_URL_SSH}"
else
  BASE_URL="${BASE_URL:-$DAO_BASE_URL_HTTPS}"
  TOOLS_URL="${TOOLS_URL:-$DAO_TOOLS_URL_HTTPS}"
fi

# checkout <name> <url> <ref> : clone (or update) $SRC/<name> and put it at <ref>
# (empty: HEAD of the remote's default branch), detached. Refuses a checkout with local changes.
checkout() {
  local name="$1" url="$2" ref="$3" dir="$SRC/$1" target
  printf '\n'
  log "======== get ${name} ========"
  if [[ -d "$dir/.git" ]]; then
    if [[ -n "$(git -C "$dir" status --porcelain --untracked-files=no)" ]]; then
      die "$dir has local changes: commit, stash or discard them, or install into another --prefix"
    fi
    log "Updating $dir from $(git -C "$dir" remote get-url origin)"
    git -C "$dir" remote set-url origin "$url"
    git -C "$dir" fetch --quiet --tags --prune origin
    git -C "$dir" remote set-head origin --auto >/dev/null
  else
    [[ -e "$dir" ]] && die "$dir exists but is not a git checkout: remove it or pick another --prefix"
    log "Cloning $url"
    git clone --quiet "$url" "$dir"
  fi
  if [[ -z "$ref" ]]; then
    target="origin/HEAD"
  elif git -C "$dir" rev-parse --verify --quiet "refs/remotes/origin/$ref" >/dev/null; then
    target="origin/$ref"                        # a branch: its latest commit on the remote
  elif git -C "$dir" rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then
    target="$ref"                               # a tag or a commit
  else
    die "$name: '$ref' is not a branch, tag or commit of $url"
  fi
  git -C "$dir" checkout --quiet --detach "$target"
  log "$name at $(git -C "$dir" log -1 --format='%h %s (%cs)') [${ref:-HEAD}]"
}

version_line() {   # version_line <name> <ref> : what is checked out, for $PREFIX/VERSION
  local dir="$SRC/$1"
  printf '%-9s %s  build=%s  date=%s  ref=%s  remote=%s\n' "$1" \
    "$(git -C "$dir" rev-parse HEAD)" \
    "$(git -C "$dir" describe --tags --always --long 2>/dev/null)" \
    "$(git -C "$dir" log -1 --format=%cs)" \
    "${2:-HEAD}" "$(git -C "$dir" remote get-url origin)"
}

bootstrap_conda() {
  printf '\n'
  log "======== install python environment ========"
  unset PYTHONPATH PYTHONHOME 2>/dev/null || true

  mkdir -p "$CONDA_ROOT/bin"
  export MAMBA_ROOT_PREFIX="$CONDA_ROOT"
  local mamba="$CONDA_ROOT/bin/micromamba"
  local conda_log="$LOGS/conda.log"

  if [[ ! -x "$mamba" ]]; then
    local url tarball
    url="$(micromamba_tarball_url)"
    tarball="$(mktemp "${TMPDIR:-/tmp}/micromamba.XXXXXX.tar.bz2")"
    log "Downloading micromamba ($OS_FAMILY/$ARCH)..."
    download "$url" "$tarball"
    tar -xjf "$tarball" -C "$CONDA_ROOT" bin/micromamba
    rm -f "$tarball"
    chmod +x "$mamba"
  else
    log "micromamba already present at $mamba"
  fi

  local env_yml="$SCRIPT_DIR/env-portable.yml"
  [[ -f "$env_yml" ]] || die "Missing $env_yml"

  export MAMBA_NO_BANNER=1
  if "$mamba" env list 2>/dev/null | awk '{print $1}' | grep -qx "$DAO_ENV_NAME"; then
    run_with_progress "conda env update" "$conda_log" -- \
      "$mamba" install -y -n "$DAO_ENV_NAME" -f "$env_yml" -c conda-forge --override-channels
  else
    run_with_progress "conda env create" "$conda_log" -- \
      "$mamba" create -y -n "$DAO_ENV_NAME" -f "$env_yml" -c conda-forge --override-channels
  fi

  activate_dao_env >/dev/null
  log "Python ready: $(command -v python) ($(python --version 2>&1))"
  {
    strip_conda_protobuf
    match_pip_protobuf_to_protoc
  } >>"$conda_log" 2>&1 || true
  log "======== install python environment: done ========"
}

install_waf() {
  mkdir -p "$DAOROOT/bin"
  if [[ ! -x "$DAOROOT/bin/waf" ]]; then
    log "Installing waf ${WAF_VERSION} into \$DAOROOT/bin"
    download "$WAF_URL" "$DAOROOT/bin/waf-${WAF_VERSION}"
    chmod +x "$DAOROOT/bin/waf-${WAF_VERSION}"
    ln -sfn "waf-${WAF_VERSION}" "$DAOROOT/bin/waf"
  else
    log "waf already at $DAOROOT/bin/waf"
  fi
  install_protoc_shim
  export PATH="$DAOROOT/bin:$PATH"
  log "Using protoc=$(command -v protoc) ($(protoc --version 2>/dev/null || echo '?'))"
}

waf_build_install() {   # waf_build_install <src> [extra waf configure options...]
  local src="$1" name
  shift
  name="$(basename "$src")"
  printf '\n'
  log "======== install ${name} ========"
  run_with_progress "install ${name}" "$LOGS/waf-${name}.log" -- bash -c '
    set -euo pipefail
    cd "$1"
    rm -rf build .lock-waf* 2>/dev/null || true
    waf configure --prefix="$2" "${@:4}"
    waf build -j"$3"
    waf install
  ' _ "$src" "$DAOROOT" "$(nproc_jobs)" "$@"
  log "======== install ${name}: done ========"
}

setup_homebrew_build_paths() {
  # macOS: clang does not look in the Homebrew prefix (zmq, yaml-cpp, ... live there).
  [[ "$OS_FAMILY" == "macos" ]] || return 0
  local p brew_prefix=""
  for p in "$(brew --prefix 2>/dev/null || true)" /opt/homebrew /usr/local; do
    if [[ -n "$p" && -d "$p/include" ]]; then brew_prefix="$p"; break; fi
  done
  [[ -n "$brew_prefix" ]] || return 0
  export CPATH="$brew_prefix/include${CPATH:+:$CPATH}"
  export LIBRARY_PATH="$brew_prefix/lib${LIBRARY_PATH:+:$LIBRARY_PATH}"
  export PKG_CONFIG_PATH="$brew_prefix/lib/pkgconfig:$brew_prefix/share/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  export DYLD_LIBRARY_PATH="$brew_prefix/lib:${DAOROOT}/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
  p="$(brew --prefix openblas 2>/dev/null || echo "$brew_prefix/opt/openblas")"   # keg-only
  if [[ -d "$p/lib" ]]; then
    export CPATH="$p/include:$CPATH" LIBRARY_PATH="$p/lib:$LIBRARY_PATH" \
           PKG_CONFIG_PATH="$p/lib/pkgconfig:$PKG_CONFIG_PATH"
  fi
  log "Homebrew prefix $brew_prefix added to the compiler/linker search paths"
}

write_env_script() {
  local env_file="$PREFIX/env.sh"
  cat > "$env_file" <<EOF
# Generated by dao install.sh -- source this before using dao (bash or zsh):
#   source $env_file

export DAOROOT="$DAOROOT"
export DAODATA="$DAODATA"
export DAO_PREFIX="$PREFIX"
export DAO_SRC="$SRC"
export CONDA_ROOT="$CONDA_ROOT"
export MAMBA_ROOT_PREFIX="$CONDA_ROOT"

# --- isolation: nothing from another dao or conda install may leak into this one ---
_dao_strip() {   # _dao_strip <VAR> : drop the ':'-separated entries of \$VAR that belong to another install
  local val out="" e
  eval "val=\\"\\\${\$1:-}\\""
  while [ -n "\$val" ]; do
    e="\${val%%:*}"
    case "\$val" in *:*) val="\${val#*:}" ;; *) val="" ;; esac
    case "\$e" in
      ""|*/DAOROOT/*|*conda*|*mamba*|*/envs/*) ;;
      *) out="\${out:+\$out:}\$e" ;;
    esac
  done
  export "\$1=\$out"
}
_dao_strip PATH
_dao_strip LD_LIBRARY_PATH
unset CONDA_DEFAULT_ENV CONDA_PREFIX CONDA_SHLVL CONDA_PROMPT_MODIFIER CONDA_EXE CONDA_PYTHON_EXE \\
      _CE_CONDA _CE_M PYTHONHOME PYTHONSTARTUP
unset -f conda __conda_activate __conda_exe __conda_hashr __conda_reactivate 2>/dev/null || true
unset -f _dao_strip
export PYTHONNOUSERSITE=1      # no ~/.local site-packages

# the GUIs are PyQt5: pyqtgraph would otherwise take PySide6 / PyQt6 when one is installed too
export PYQTGRAPH_QT_LIB=PyQt5

# tmux needs a terminfo entry for \$TERM: fall back on a common one for a terminal it does not know
if command -v infocmp >/dev/null 2>&1 && ! infocmp "\${TERM:-dumb}" >/dev/null 2>&1; then
  export TERM=xterm-256color
fi

# the private micromamba env "$DAO_ENV_NAME"
if [[ -x "\$CONDA_ROOT/bin/micromamba" ]]; then
  _dao_sh=bash; [ -n "\${ZSH_VERSION:-}" ] && _dao_sh=zsh
  eval "\$("\$CONDA_ROOT/bin/micromamba" shell hook -s \$_dao_sh)"
  unset _dao_sh
  micromamba activate $DAO_ENV_NAME
fi
# the env's python / pip first, whatever the hook did (PEP 668)
if [[ -x "\$CONDA_ROOT/envs/$DAO_ENV_NAME/bin/python" ]]; then
  export CONDA_PREFIX="\$CONDA_ROOT/envs/$DAO_ENV_NAME"
  export PATH="\$CONDA_PREFIX/bin:\$CONDA_ROOT/bin:\$PATH"
fi

export PATH="\$DAOROOT/bin:\$PATH"
export PYTHONPATH="\$DAOROOT/python"
export PKG_CONFIG_PATH="\$DAOROOT/lib/pkgconfig:\$DAOROOT/lib64/pkgconfig"
export NODE_PATH="\$DAOROOT/lib/node_modules"

if [[ "\$(uname -s)" == "Darwin" ]]; then
  export DYLD_LIBRARY_PATH="\${DYLD_LIBRARY_PATH:+\$DYLD_LIBRARY_PATH:}\$DAOROOT/lib:\$DAOROOT/lib64:/opt/homebrew/lib:/usr/local/lib"
  export LD_LIBRARY_PATH="\${LD_LIBRARY_PATH:+\$LD_LIBRARY_PATH:}\$DAOROOT/lib:\$DAOROOT/lib64:/opt/homebrew/lib:/usr/local/lib"
  export CPATH="\${CPATH:+\$CPATH:}/opt/homebrew/include:/usr/local/include"
  export PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig:\${PKG_CONFIG_PATH:-}"
else
  export LD_LIBRARY_PATH="\${LD_LIBRARY_PATH:+\$LD_LIBRARY_PATH:}\$DAOROOT/lib:\$DAOROOT/lib64"
fi
EOF
  log "Wrote environment script: $env_file"
}

# ask_dir <question> <value from the option> <default> : prints the absolute folder (created).
# The option wins; else asked when interactive; else the default.
ask_dir() {
  local q="$1" opt="$2" def="$3" reply dir
  if [[ -n "$opt" ]]; then
    dir="$opt"
  elif [[ "$INTERACTIVE" == 1 ]]; then
    read -r -p "$q [$def]: " reply </dev/tty || true
    dir="${reply:-$def}"
  else
    dir="$def"
  fi
  dir="${dir/#\~/$HOME}"
  (cd / && mkdir -p "$dir" && cd "$dir" && pwd) || die "cannot create $dir"
}

# Offer to source env.sh from the shell startup file, in a block of its own that a
# re-install replaces (and that is easy to remove by hand).
RC_BEGIN="# >>> dao install >>>"
RC_END="# <<< dao install <<<"
RC_DONE=""
setup_shell_rc() {
  local rc
  if [[ -n "$RC_FILE_OPT" ]]; then
    rc="${RC_FILE_OPT/#\~/$HOME}"
  else
    case "$(basename "${SHELL:-bash}")" in
      zsh) rc="$HOME/.zshrc" ;;
      *)   rc="$HOME/.bashrc" ;;
    esac
  fi
  case "$RC_MODE" in
    no)  return 0 ;;
    ask) [[ "$INTERACTIVE" == 1 ]] || return 0
         printf '\n'
         ask_yn "Source $PREFIX/env.sh in every new terminal (adds 3 lines to $rc)?" "default_n" </dev/tty \
           || { log "$rc not changed."; return 0; } ;;
  esac
  touch "$rc"
  if grep -qF "$RC_BEGIN" "$rc"; then
    # replace our previous block (another install path, maybe)
    local tmp
    tmp="$(mktemp)"
    awk -v b="$RC_BEGIN" -v e="$RC_END" '$0==b{skip=1;next} $0==e{skip=0;next} !skip' "$rc" > "$tmp"
    cat "$tmp" > "$rc"
    rm -f "$tmp"
  fi
  {
    printf '%s\n' "$RC_BEGIN"
    printf '[ -f "%s/env.sh" ] && . "%s/env.sh"\n' "$PREFIX" "$PREFIX"
    printf '%s\n' "$RC_END"
  } >> "$rc"
  RC_DONE="$rc"
  log "Added to $rc: source $PREFIX/env.sh (remove the '$RC_BEGIN' block to undo)"
}

verify_install() {
  printf '\n'
  log "======== verify install ========"
  local out rc=0
  out="$(bash -c '
    set -e
    source "$1/env.sh" >/dev/null 2>&1
    python -c "import dao, daoTools" 2>&1
    command -v daoPixelCalibrate >/dev/null || command -v daoShmViewer.py >/dev/null
  ' _ "$PREFIX" 2>&1)" || rc=$?
  if [[ $rc -ne 0 ]]; then
    warn "Sanity check failed: after 'source env.sh', 'import dao, daoTools' or the daoTools apps did not work:"
    printf '%s\n' "$out" >&2
  else
    log "OK: after 'source env.sh', 'import dao, daoTools' works and the daoTools apps are on PATH."
  fi
  log "======== verify install: done ========"
}

main() {
  detect_os
  log "OS=$OS_FAMILY arch=$ARCH"
  check_system_deps

  INTERACTIVE=0
  [[ "$ASSUME_YES" != 1 && -t 0 ]] && INTERACTIVE=1

  PREFIX="$(ask_dir "Install path (sources, conda env, env.sh)" "$PREFIX_OPT" \
                    "${DAO_INSTALL_PREFIX:-$HOME/daoInstall}")"
  DAOROOT="$(ask_dir "DAOROOT (installed programs and libraries)" "$DAOROOT_OPT" "$PREFIX/DAOROOT")"
  DAODATA="$(ask_dir "DAODATA (data, configuration, calibration)" "$DAODATA_OPT" "$PREFIX/DAODATA")"
  CONDA_ROOT="$PREFIX/conda"
  SRC="$PREFIX/src"
  LOGS="$PREFIX/logs"
  export DAOROOT DAODATA CONDA_ROOT

  if [[ -n "$(ls -A "$DAOROOT" 2>/dev/null)" && "$INTERACTIVE" == 1 ]]; then
    warn "$DAOROOT is not empty: this installs daoBase and daoTools over what is there."
    ask_yn "Continue?" "default_y" || die "aborted"
  fi

  log "PREFIX=$PREFIX"
  log "DAOROOT=$DAOROOT"
  log "DAODATA=$DAODATA"
  log "daoBase:  $BASE_URL  [${BASE_REF:-HEAD}]"
  log "daoTools: $TOOLS_URL  [${TOOLS_REF:-HEAD}]"
  mkdir -p "$DAOROOT" "$DAODATA" "$CONDA_ROOT" "$SRC" "$LOGS"

  checkout daoBase  "$BASE_URL"  "$BASE_REF"
  checkout daoTools "$TOOLS_URL" "$TOOLS_REF"
  {
    echo "dao install, $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(hostname)"
    version_line daoBase  "$BASE_REF"
    version_line daoTools "$TOOLS_REF"
  } > "$PREFIX/VERSION"

  ENABLE_CUDA=0
  if [[ "$NO_CUDA" == 1 ]]; then
    log "--no-cuda: building without GPU support."
    hide_cuda_from_path
  elif cuda_working; then
    log "CUDA found ($(command -v nvcc)): GPU support enabled (--no-cuda to build without)"
    ENABLE_CUDA=1
  else
    log "CUDA not detected: building without GPU support."
  fi

  bootstrap_conda
  install_waf

  export PATH="$DAOROOT/bin:$PATH"
  export PYTHONPATH="$DAOROOT/python"
  export PKG_CONFIG_PATH="$DAOROOT/lib/pkgconfig:$DAOROOT/lib64/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  export LD_LIBRARY_PATH="$DAOROOT/lib:$DAOROOT/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  setup_homebrew_build_paths

  if [[ "$ENABLE_CUDA" == 1 ]]; then
    waf_build_install "$SRC/daoBase"
  else
    waf_build_install "$SRC/daoBase" --without-gpu     # daoBase finds cuda.h by itself, not via PATH
  fi
  waf_build_install "$SRC/daoTools"
  mkdir -p "$DAODATA/config" "$DAODATA/calibration"
  cp "$PREFIX/VERSION" "$DAOROOT/VERSION"      # what this DAOROOT was built from

  write_env_script
  verify_install
  setup_shell_rc

  local how
  if [[ -n "$RC_DONE" ]]; then
    how="  New terminals source it by themselves ($RC_DONE). In this one:"
  else
    how="  In EVERY new terminal, before any dao command:"
  fi
  cat <<EOF

========================================================================
Install complete:
$(sed 's/^/  /' "$PREFIX/VERSION")

$how

      source $PREFIX/env.sh

  It activates the private conda env "$DAO_ENV_NAME" (under $CONDA_ROOT, no
  other conda is touched) and sets DAOROOT, DAODATA, PATH, PYTHONPATH...

  DAOROOT=$DAOROOT
  DAODATA=$DAODATA
  CUDA:   $([[ "$ENABLE_CUDA" == "1" ]] && echo enabled || echo disabled)
  logs:   $LOGS
========================================================================
EOF
}

main
