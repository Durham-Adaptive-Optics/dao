#!/usr/bin/env bash
# Shared helpers for the dao installer (install.sh).

set -euo pipefail

log()  { printf '[dao] %s\n' "$*"; }
warn() { printf '[dao] WARNING: %s\n' "$*" >&2; }
die()  { printf '[dao] ERROR: %s\n' "$*" >&2; exit 1; }

# Draw a single-line progress bar: progress_bar <0-100> <label>
progress_bar() {
  local pct="$1" label="${2:-}"
  local width=36 filled empty i bar
  if [[ "$pct" -lt 0 ]]; then pct=0; fi
  if [[ "$pct" -gt 100 ]]; then pct=100; fi
  filled=$(( pct * width / 100 ))
  empty=$(( width - filled ))
  bar=""
  i=0
  while [[ $i -lt $filled ]]; do bar="${bar}#"; i=$((i + 1)); done
  i=0
  while [[ $i -lt $empty ]]; do bar="${bar}-"; i=$((i + 1)); done
  printf '\r[dao] [%s] %3d%% %s' "$bar" "$pct" "$label"
  # clear any leftover characters from a longer previous label
  tput el 2>/dev/null || printf '    '
}

progress_bar_done() {
  progress_bar 100 "${1:-done}"
  printf '\n'
}

# Run a long command quietly; show a progress bar driven by log keywords.
# Usage: run_with_progress "label" logfile -- cmd args...
run_with_progress() {
  local title="$1" logfile="$2"
  shift 2
  if [[ "${1:-}" == "--" ]]; then shift; fi

  mkdir -p "$(dirname "$logfile")"
  : >"$logfile"

  log "$title (details → $logfile)"
  "$@" >>"$logfile" 2>&1 &
  local pid=$!
  local pct=1 stage="starting" spin=0
  local frames='|/-\'
  local log_bytes=0 new_bytes done_dl=0 stage_floor=1 stage_ceil=10
  local tick=0

  # Monotonic bump toward a ceiling (never jumps backward).
  _bump_toward() {
    local target="$1" step="${2:-1}"
    if [[ $pct -lt $target ]]; then
      pct=$((pct + step))
      if [[ $pct -gt $target ]]; then pct=$target; fi
    fi
  }

  while kill -0 "$pid" 2>/dev/null; do
    tick=$((tick + 1))
    new_bytes=0
    if [[ -f "$logfile" ]]; then
      new_bytes="$(wc -c <"$logfile" 2>/dev/null | tr -d ' ' || echo 0)"
    fi
    # Count finished downloads (micromamba / conda phrases)
    done_dl="$(grep -c -iE 'Download complete|finished download|downloaded | \.\.\. done$' "$logfile" 2>/dev/null || true)"
    # Prefer *recent* log lines for the active stage (whole-file "Download" stuck us before)
    local recent
    recent="$(tail -n 40 "$logfile" 2>/dev/null || true)"

    if printf '%s\n' "$recent" | grep -q -iE "'install' finished"; then
      stage="waf install"; stage_floor=88; stage_ceil=96
    elif printf '%s\n' "$recent" | grep -q -iE '^\* +install |^installing '; then
      stage="waf install"; stage_floor=78; stage_ceil=90
    elif printf '%s\n' "$recent" | grep -q -iE "'build' finished|Waf: Leaving directory"; then
      stage="waf build done"; stage_floor=70; stage_ceil=77
    elif printf '%s\n' "$recent" | grep -q -iE '\[\s*[0-9]+/[0-9]+\]|compiling |linking |cxx:|c:'; then
      stage="waf build"; stage_floor=35; stage_ceil=69
      # Try to parse [n/N] compile progress from latest matching line
      local prog
      prog="$(printf '%s\n' "$recent" | grep -oE '\[[[:space:]]*[0-9]+/[0-9]+\]' | tail -1 || true)"
      if [[ -n "$prog" ]]; then
        local cur tot
        cur="$(printf '%s' "$prog" | tr -d '[] ' | cut -d/ -f1)"
        tot="$(printf '%s' "$prog" | tr -d '[] ' | cut -d/ -f2)"
        if [[ "$tot" =~ ^[0-9]+$ && "$tot" -gt 0 && "$cur" =~ ^[0-9]+$ ]]; then
          pct=$(( 35 + (cur * 34 / tot) ))
          stage="waf build ($cur/$tot)"
        fi
      fi
    elif printf '%s\n' "$recent" | grep -q -iE 'Waf: Entering directory|Building project'; then
      stage="waf build"; stage_floor=30; stage_ceil=40
    elif printf '%s\n' "$recent" | grep -q -iE 'configure finished|Checking for|Setting top to|Setting out to'; then
      stage="waf configure"; stage_floor=8; stage_ceil=28
    elif printf '%s\n' "$recent" | grep -q -iE 'Pip subprocess|Running pip|Installing collected|Successfully installed'; then
      stage="pip packages"; stage_floor=85; stage_ceil=96
    elif printf '%s\n' "$recent" | grep -q -iE 'Linking|hard-linking|Transaction finished|Executing transaction'; then
      stage="linking packages"; stage_floor=70; stage_ceil=84
    elif printf '%s\n' "$recent" | grep -q -iE 'Extracting|Verifying transaction|Preparing transaction'; then
      stage="extracting"; stage_floor=58; stage_ceil=69
    elif printf '%s\n' "$recent" | grep -q -iE 'Download|Downloading|Fetching|Getting '; then
      stage="downloading"; stage_floor=20; stage_ceil=57
    elif printf '%s\n' "$recent" | grep -q -iE 'Transaction|Confirming|Package plan|Total download'; then
      stage="transaction"; stage_floor=14; stage_ceil=19
    elif printf '%s\n' "$recent" | grep -q -iE 'Solving|Looking for|specs|conda-forge'; then
      stage="solving deps"; stage_floor=5; stage_ceil=13
    else
      stage="working"; stage_floor=1; stage_ceil=8
    fi

    # Enter stage floor once
    if [[ $pct -lt $stage_floor ]]; then
      pct=$stage_floor
    fi

    # Advance inside the stage:
    #  - log growth → activity
    #  - completed downloads → real progress during long download phase
    #  - slow time creep so it never looks frozen
    if [[ "$stage" == "downloading" ]]; then
      local dl_pct=$stage_floor
      if [[ "$done_dl" -gt 0 ]]; then
        # Map N completed downloads into [floor, ceil); assume ~40 pkgs typical
        dl_pct=$(( stage_floor + (done_dl * (stage_ceil - stage_floor) / 40) ))
        if [[ $dl_pct -ge $stage_ceil ]]; then dl_pct=$((stage_ceil - 1)); fi
      fi
      if [[ $new_bytes -gt $log_bytes ]]; then
        _bump_toward "$dl_pct" 2
        # also nudge if bytes grew but count lagged
        _bump_toward $((pct + 1)) 1
      else
        # stalled bytes: creep slowly up to ceil-1
        if [[ $((tick % 3)) -eq 0 ]]; then
          _bump_toward $((stage_ceil - 1)) 1
        fi
      fi
      if [[ "$done_dl" -gt 0 ]]; then
        _bump_toward "$dl_pct" 3
        stage="downloading (${done_dl} pkgs)"
      fi
    else
      if [[ $new_bytes -gt $log_bytes ]]; then
        _bump_toward $((stage_ceil - 1)) 2
      elif [[ $((tick % 4)) -eq 0 ]]; then
        _bump_toward $((stage_ceil - 1)) 1
      fi
    fi

    if [[ $pct -ge 99 ]]; then pct=99; fi
    log_bytes=$new_bytes

    spin=$(( (spin + 1) % 4 ))
    local frame
    frame="$(printf '%s' "$frames" | cut -c$((spin + 1)))"
    progress_bar "$pct" "$stage  $frame"
    sleep 0.35
  done

  local rc=0
  wait "$pid" || rc=$?
  if [[ $rc -ne 0 ]]; then
    printf '\n'
    warn "$title failed (exit $rc). Last log lines:"
    tail -n 40 "$logfile" >&2 || true
    die "$title failed — full log: $logfile"
  fi
  progress_bar_done "$title"
}


ask_yn() {
  # ask_yn "prompt" [default_y|default_n]
  local prompt="$1"
  local def="${2:-default_y}"
  local hint reply
  if [[ "$def" == "default_y" ]]; then
    hint="[Y/n]"
  else
    hint="[y/N]"
  fi
  while true; do
    read -r -p "$prompt $hint " reply || true
    reply="${reply:-}"
    if [[ -z "$reply" ]]; then
      [[ "$def" == "default_y" ]] && return 0 || return 1
    fi
    case "$(printf '%s' "$reply" | tr '[:upper:]' '[:lower:]')" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *) echo "Please answer y or n." ;;
    esac
  done
}

detect_os() {
  local uname_s uname_m
  uname_s="$(uname -s)"
  uname_m="$(uname -m)"
  case "$uname_s" in
    Linux)
      if grep -qi microsoft /proc/version 2>/dev/null || grep -qi wsl /proc/version 2>/dev/null; then
        OS_FAMILY="wsl"
      else
        OS_FAMILY="linux"
      fi
      ;;
    Darwin) OS_FAMILY="macos" ;;
    *) die "Unsupported OS: $uname_s" ;;
  esac
  case "$uname_m" in
    x86_64|amd64) ARCH="x86_64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) die "Unsupported architecture: $uname_m" ;;
  esac
  export OS_FAMILY ARCH
}

micromamba_tarball_url() {
  # Single ~10MB binary + fast C++ solver (orders of magnitude faster than classic conda).
  case "$OS_FAMILY-$ARCH" in
    linux-x86_64|wsl-x86_64) echo "https://micro.mamba.pm/api/micromamba/linux-64/latest" ;;
    linux-arm64|wsl-arm64)   echo "https://micro.mamba.pm/api/micromamba/linux-aarch64/latest" ;;
    macos-x86_64)            echo "https://micro.mamba.pm/api/micromamba/osx-64/latest" ;;
    macos-arm64)             echo "https://micro.mamba.pm/api/micromamba/osx-arm64/latest" ;;
    *) die "No micromamba build for $OS_FAMILY/$ARCH" ;;
  esac
}

download() {
  local url="$1" dest="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$dest"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$dest" "$url"
  else
    die "Need curl or wget to download $url"
  fi
}

nproc_jobs() {
  if command -v nproc >/dev/null 2>&1; then
    nproc
  elif [[ "$OS_FAMILY" == "macos" ]]; then
    sysctl -n hw.ncpu
  else
    echo 4
  fi
}

cuda_working() {
  # Returns 0 if nvcc is usable and (optionally) a GPU is visible.
  command -v nvcc >/dev/null 2>&1 || return 1
  if command -v nvidia-smi >/dev/null 2>&1; then
    nvidia-smi >/dev/null 2>&1 || return 1
  fi
  return 0
}

hide_cuda_from_path() {
  # Temporarily hide CUDA so waf configure skips GPU builds.
  local new_path="" part
  IFS=':' read -ra _parts <<< "${PATH:-}"
  for part in "${_parts[@]}"; do
    case "$part" in
      *cuda*|*CUDA*|*nvidia*) continue ;;
      *) new_path="${new_path:+$new_path:}$part" ;;
    esac
  done
  export PATH="$new_path"
  hash -r 2>/dev/null || true
  unset CUDA_HOME CUDA_PATH CUDA_ROOT 2>/dev/null || true
}

# Manual install command shown to the user when required system deps are missing.
# Never runs sudo/brew itself — just tells the user exactly what to run.
# Required: compilers, pkg-config, git, protoc + libprotobuf, libzmq, yaml-cpp, libnuma (daoBase).
# Optional (daoTools builds more tools when present): openblas, fftw3, cfitsio, fmt, CLI11, tmux, redis.
_system_deps_hint() {
  case "$OS_FAMILY" in
    linux|wsl)
      if command -v apt-get >/dev/null 2>&1; then
        cat <<'EOF'
sudo apt-get update
sudo apt-get install -y \
  build-essential pkg-config git curl ca-certificates \
  libprotobuf-dev protobuf-compiler libzmq3-dev libyaml-cpp-dev libnuma-dev numactl \
  libopenblas-dev libfftw3-dev libcfitsio-dev libfmt-dev libcli11-dev \
  tmux redis-server libgl1 libxkbcommon0 libdbus-1-3
EOF
      elif command -v dnf >/dev/null 2>&1; then
        cat <<'EOF'
sudo dnf install -y \
  gcc gcc-c++ make pkgconf-pkg-config git curl \
  protobuf-devel protobuf-compiler zeromq-devel yaml-cpp-devel numactl-devel numactl \
  openblas-devel fftw-devel cfitsio-devel fmt-devel cli11-devel tmux redis
EOF
      elif command -v yum >/dev/null 2>&1; then
        cat <<'EOF'
sudo yum install -y \
  gcc gcc-c++ make pkgconfig git curl \
  protobuf-devel protobuf-compiler zeromq-devel yaml-cpp-devel numactl-devel numactl \
  openblas-devel fftw-devel cfitsio-devel fmt-devel tmux redis
EOF
      else
        echo "No apt/yum/dnf found — install the build deps manually (see the daoBase / daoTools READMEs)."
      fi
      ;;
    macos)
      cat <<'EOF'
brew install pkg-config git protobuf zeromq yaml-cpp openblas fftw cfitsio fmt cli11 tmux redis
EOF
      ;;
  esac
}

# Verify required build tools/libraries are present; exit with a copy-pasteable
# recommendation if anything is missing. Never installs anything.
check_system_deps() {
  local missing=() optional=() pkg

  command -v cc  >/dev/null 2>&1 || command -v gcc >/dev/null 2>&1 || missing+=("C compiler (gcc/cc)")
  command -v c++ >/dev/null 2>&1 || command -v g++ >/dev/null 2>&1 || missing+=("C++ compiler (g++/c++)")
  command -v pkg-config >/dev/null 2>&1 || missing+=("pkg-config")
  command -v protoc     >/dev/null 2>&1 || missing+=("protoc (protobuf-compiler)")
  command -v git        >/dev/null 2>&1 || missing+=("git")
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || missing+=("curl or wget")

  if command -v pkg-config >/dev/null 2>&1; then
    for pkg in libzmq protobuf yaml-cpp; do
      pkg-config --exists "$pkg" 2>/dev/null || missing+=("$pkg (dev/headers)")
    done
    for pkg in openblas fftw3f cfitsio fmt; do
      pkg-config --exists "$pkg" 2>/dev/null || optional+=("$pkg")
    done
  fi
  if [[ "$OS_FAMILY" != "macos" && ! -e /usr/include/numa.h ]]; then
    missing+=("libnuma (dev/headers)")
  fi
  command -v tmux >/dev/null 2>&1 || optional+=("tmux")
  if [[ "$OS_FAMILY" == "macos" ]]; then
    command -v brew >/dev/null 2>&1 || missing+=("Homebrew (https://brew.sh)")
  fi

  if [[ ${#optional[@]} -gt 0 ]]; then
    warn "Optional, not found: ${optional[*]} (daoTools builds without the tools that need them)"
  fi
  if [[ ${#missing[@]} -eq 0 ]]; then
    log "System build dependencies look OK."
    return 0
  fi

  warn "Missing system build dependencies:"
  local m
  for m in "${missing[@]}"; do
    printf '  - %s\n' "$m" >&2
  done
  echo "" >&2
  echo "Install them (this also installs the optional ones), then re-run install.sh:" >&2
  echo "" >&2
  _system_deps_hint >&2
  die "Missing system build dependencies (see above)."
}

protobuf_spec_for_protoc() {
  # protobuf_spec_for_protoc "29.3" -> pip requirement whose python major matches the protoc that
  # generated the *_pb2.py files (the runtime refuses another major, and an older minor):
  #   protoc 3.x -> 3.20.3 | 21-25 -> 4.N | 26-29 -> 5.N | 30-33 -> 6.N | 34+ -> 7.N   (N.minor.patch)
  local ver="${1%%-*}" major minor patch py
  IFS=. read -r major minor patch <<< "$ver"
  minor="${minor:-0}"; patch="${patch:-0}"
  [[ "$major" =~ ^[0-9]+$ ]] || return 1
  if   (( major <= 20 )); then echo "protobuf==3.20.3"; return 0
  elif (( major <= 25 )); then py=4
  elif (( major <= 29 )); then py=5
  elif (( major <= 33 )); then py=6
  else                         py=7
  fi
  echo "protobuf>=${py}.${major}.${minor},<$((py + 1))"
}

match_pip_protobuf_to_protoc() {
  # Align pip protobuf with the protoc that generated the python bindings (else `import dao` fails with
  # "Detected mismatched Protobuf Gencode/Runtime major versions").
  local ver spec
  if ! command -v protoc >/dev/null 2>&1; then
    return 0
  fi
  ver="$(protoc --version 2>/dev/null | awk '{print $2}')"
  if spec="$(protobuf_spec_for_protoc "$ver")"; then
    log "protoc $ver -> pip $spec"
    env_pip install -q "$spec" || warn "pip install $spec failed: 'import dao' may report mismatched protobuf versions"
  else
    warn "Unknown protoc version '$ver'; leaving pip protobuf as installed."
  fi
}

env_prefix() {
  # Absolute path to the dao micromamba/conda env.
  if [[ -n "${CONDA_PREFIX:-}" && -x "${CONDA_PREFIX}/bin/python" ]]; then
    echo "$CONDA_PREFIX"
    return 0
  fi
  if [[ -n "${MAMBA_ROOT_PREFIX:-}" && -x "${MAMBA_ROOT_PREFIX}/envs/${DAO_ENV_NAME:-dao}/bin/python" ]]; then
    echo "${MAMBA_ROOT_PREFIX}/envs/${DAO_ENV_NAME:-dao}"
    return 0
  fi
  if [[ -n "${CONDA_ROOT:-}" && -x "${CONDA_ROOT}/envs/${DAO_ENV_NAME:-dao}/bin/python" ]]; then
    echo "${CONDA_ROOT}/envs/${DAO_ENV_NAME:-dao}"
    return 0
  fi
  return 1
}

env_python() {
  local prefix
  prefix="$(env_prefix)" || die "dao env python not found (micromamba activate failed?)"
  echo "${prefix}/bin/python"
}

env_pip() {
  # Always use the env interpreter — never system pip (PEP 668).
  local py
  py="$(env_python)"
  "$py" -m pip "$@"
}

activate_dao_env() {
  # Reliable activation without depending on shell-hook quirks.
  local prefix
  prefix="${MAMBA_ROOT_PREFIX:-${CONDA_ROOT:-}}/envs/${DAO_ENV_NAME:-dao}"
  [[ -x "$prefix/bin/python" ]] || die "Missing env at $prefix"
  export CONDA_PREFIX="$prefix"
  export CONDA_DEFAULT_ENV="${DAO_ENV_NAME:-dao}"
  export CONDA_PROMPT_MODIFIER="(${DAO_ENV_NAME:-dao}) "
  # Env bins first; do NOT put /usr/bin ahead of them (breaks pip → PEP 668).
  export PATH="${prefix}/bin:${MAMBA_ROOT_PREFIX:-${CONDA_ROOT:-}}/bin:${PATH}"
  hash -r 2>/dev/null || true
  log "Python: $(command -v python) ($(python --version 2>&1))"
  log "pip via: $(env_python) -m pip"
}

system_protoc_path() {
  # Prefer OS/Homebrew protoc over any conda copy (version mismatch breaks daoBase).
  local p
  for p in \
    /usr/bin/protoc \
    /bin/protoc \
    /opt/homebrew/bin/protoc \
    /usr/local/bin/protoc
  do
    if [[ -x "$p" ]]; then
      echo "$p"
      return 0
    fi
  done
  if command -v brew >/dev/null 2>&1; then
    p="$(brew --prefix protobuf 2>/dev/null)/bin/protoc"
    if [[ -x "$p" ]]; then
      echo "$p"
      return 0
    fi
  fi
  return 1
}

strip_conda_protobuf() {
  # conda/micromamba libprotobuf/protoc (often 25+/35+) must not shadow system 3.21 headers.
  if [[ -z "${CONDA_PREFIX:-}" && -z "${MAMBA_ROOT_PREFIX:-}" ]]; then
    return 0
  fi
  log "Removing conda protobuf/grpc stack (use system protoc + libprotobuf-dev)"
  local remover=""
  if command -v micromamba >/dev/null 2>&1; then
    remover="micromamba"
  elif command -v conda >/dev/null 2>&1; then
    remover="conda"
  fi
  if [[ -n "$remover" ]]; then
    # Force-remove even if reverse deps exist; pip protobuf stays for Python.
    if [[ "$remover" == "micromamba" ]]; then
      $remover remove -y -n "${DAO_ENV_NAME:-dao}" --force \
        libprotobuf libprotobuf-base libgrpc libabseil \
        protobuf 2>/dev/null || true
    else
      $remover remove -y --force \
        libprotobuf libprotobuf-base libgrpc libabseil \
        protobuf 2>/dev/null || true
    fi
  fi
  local prefix="${CONDA_PREFIX:-}"
  if [[ -n "$prefix" ]]; then
    rm -f "${prefix}/bin/protoc" \
          "${prefix}/bin/protoc-gen-"* 2>/dev/null || true
    rm -rf "${prefix}/include/google/protobuf" 2>/dev/null || true
    rm -f "${prefix}/lib/libprotobuf"* \
          "${prefix}/lib/pkgconfig/protobuf"*.pc 2>/dev/null || true
  fi
}

install_protoc_shim() {
  # $DAOROOT/bin is first on PATH — shim guarantees waf never picks conda protoc.
  local sys_protoc dest
  sys_protoc="$(system_protoc_path)" || die "system protoc not found (install protobuf-compiler / brew protobuf)"
  mkdir -p "$DAOROOT/bin"
  dest="$DAOROOT/bin/protoc"
  cat > "$dest" <<EOF
#!/bin/sh
# Generated by dao install.sh — always use OS/Homebrew protoc
exec "$sys_protoc" "\$@"
EOF
  chmod +x "$dest"
  log "protoc shim → $sys_protoc ($("$sys_protoc" --version 2>/dev/null || true))"
}
