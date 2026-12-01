# DAO: installer

DAO (Durham Adaptive Optics) is a real-time control framework for adaptive optics. It is made of
two repositories:

- [daoBase](https://github.com/Durham-Adaptive-Optics/daoBase): the core. Low-latency shared
  memory (SHM) between processes, commands, events and logging, with bindings for C, C++,
  Python, Rust, Julia, MATLAB and JavaScript.
- [daoTools](https://github.com/Durham-Adaptive-Optics/daoTools): the application layer.
  Real-time processes (pixel calibration, centroiding, reconstruction, integrators, telemetry)
  and the GUIs to watch them.

This repository installs both with one command, together with a private Python environment.
When it is done, `source env.sh` and everything is ready.

## Quick start

```bash
git clone https://github.com/Durham-Adaptive-Optics/dao.git
cd dao
./install.sh
```

The installer asks three questions, each with a default you can accept with Enter:

1. the install folder (default `~/daoInstall`);
2. where to put `DAOROOT` (default `<install folder>/DAOROOT`);
3. where to put `DAODATA` (default `<install folder>/DAODATA`).

At the end, it offers to add `source <install folder>/env.sh` to your `~/.bashrc` (or
`~/.zshrc`), so every new terminal is ready. Answer no to keep it manual.

Then, in a new terminal (or in every terminal, if you said no):

```bash
source ~/daoInstall/env.sh
daoShmViewer.py            # for example
```

## What it does

1. Checks the system build dependencies. If one is missing, it prints the command that installs
   them and stops. It never runs `sudo` itself.
2. Clones daoBase and daoTools from GitHub into `<install folder>/src`, at the versions you ask
   for (latest by default).
3. Downloads micromamba and creates a private conda env named `dao` (Python 3.11, numpy, PyQt5,
   pyqtgraph, ...), with the pip `protobuf` that matches your system `protoc`.
4. Downloads `waf`, then builds and installs daoBase, then daoTools, into `DAOROOT`.
   GPU support is built when CUDA is found.
5. Writes `env.sh` and `VERSION`, and checks that `import dao, daoTools` works.

Everything goes into the folders you chose. No other conda, Python or `DAOROOT` on the machine is
used or changed. `env.sh` also removes other conda and DAOROOT entries from `PATH` and
`LD_LIBRARY_PATH`, so two installs never mix.

## Install layout

```
<install folder>/
  env.sh          source it in a terminal: env "dao" active, DAOROOT, DAODATA, PATH, PYTHONPATH set
  VERSION         the exact commits installed (also copied to DAOROOT/VERSION)
  src/daoBase     the git checkouts that were built
  src/daoTools
  DAOROOT/        programs, libraries, Python modules, waf     (if not put elsewhere)
  DAODATA/        data, config/, calibration/                  (if not put elsewhere)
  conda/          micromamba and the env "dao"
  logs/           the full output of each step (conda.log, waf-daoBase.log, waf-daoTools.log)
```

## Choosing versions

By default the latest commit of each repository (HEAD of its default branch) is built. To build
given versions, use a branch, a tag or a commit:

```bash
./install.sh --dao-base-ref v1.2 --dao-tools-ref v1.2
./install.sh --dao-tools-ref my-branch
./install.sh --dao-base-ref 25e6c9e
```

`VERSION` records what was built, for example:

```
dao install, 2026-12-01T14:02:11Z on gpc
daoBase   25e6c9e0fd84...  build=v0.0.1-42-g25e6c9e  date=2026-11-26  ref=HEAD  remote=https://github.com/...
daoTools  6ac2779e3ac2...  build=6ac2779             date=2026-11-24  ref=HEAD  remote=https://github.com/...
```

`build` is `git describe`: the last tag, the number of commits since it, and the commit (only the
commit when the repository has no tag).

## Options

```
./install.sh [options]

  -h, --help              show the help and exit
  --prefix DIR            install folder (default: asked, proposed $DAO_INSTALL_PREFIX or ~/daoInstall)
  --daoroot DIR           DAOROOT (default: asked, proposed <prefix>/DAOROOT)
  --daodata DIR           DAODATA (default: asked, proposed <prefix>/DAODATA)
  --dao-base-ref REF      daoBase version: a branch, a tag or a commit (default: HEAD)
  --dao-tools-ref REF     daoTools version (default: HEAD)
  --dao-base-url URL      daoBase repository (default: GitHub, https)
  --dao-tools-url URL     daoTools repository (default: GitHub, https)
  --ssh                   clone from GitHub over ssh (git@github.com:...)
  --no-cuda               build without GPU support even when CUDA is found
  --rc                    add "source <prefix>/env.sh" to ~/.bashrc (~/.zshrc for zsh) without asking
  --no-rc                 never touch the shell startup file (the default with -y)
  --rc-file FILE          the startup file to use instead
  -y, --yes               no questions: use the options and the defaults
```

A non-interactive install, for a script or a CI job:

```bash
./install.sh -y --prefix /opt/dao --dao-base-ref v1.2 --dao-tools-ref v1.2
```

## Updating, or several installs

Re-running the installer on the same folder updates it. The checkouts in `src/` are fetched and
moved to the requested versions, then rebuilt. It refuses to do it when a checkout has local
changes: commit, stash or discard them first, or install into another folder.

To keep several versions side by side, install each into its own folder and source the `env.sh`
of the one you want. Only one `env.sh` should be sourced per terminal.

If you accepted the `~/.bashrc` change, it is the block between `# >>> dao install >>>` and
`# <<< dao install <<<`. A re-install replaces it (it never adds a second one). Delete the block to
undo it.

## System dependencies

The installer checks them and prints the command for your system (apt, dnf, yum or Homebrew).
On Ubuntu / Debian:

```bash
sudo apt-get update
sudo apt-get install -y \
  build-essential pkg-config git curl ca-certificates \
  libprotobuf-dev protobuf-compiler libzmq3-dev libyaml-cpp-dev libnuma-dev numactl \
  libopenblas-dev libfftw3-dev libcfitsio-dev libfmt-dev libcli11-dev \
  tmux redis-server libgl1 libxkbcommon0 libdbus-1-3
```

Required: a C/C++ compiler, `pkg-config`, `git`, `curl` (or `wget`), `protoc` with libprotobuf,
libzmq, yaml-cpp and libnuma. The others are optional: without them, daoTools leaves out the
tools that need them (OpenBLAS: the MVM, FFTW: the correlation centroider, CFITSIO: the DAQ,
tmux: the session scripts). With `node` and `node-gyp`, the JavaScript binding is built too; with
Rust (`cargo`, rustc 1.75 or newer), the terminal viewer `daoShmTui`.

An internet connection is needed (GitHub, micromamba, conda-forge, PyPI, waf.io), and about
4 GB of disk (most of it the conda env and its package cache).

## Troubleshooting

- **A step failed:** the installer prints the last lines of its log; the full log is in
  `<install folder>/logs/`.
- **`import dao` reports mismatched protobuf versions:** the pip `protobuf` must match the
  system `protoc`. Re-run the installer, which aligns them.
- **A conda env is active in your shell:** it does not matter. The installer runs in a clean
  environment, and `env.sh` deactivates other conda envs. Use `source env.sh`, not
  `conda activate`.
- **WSL:** install in your Linux home (not under `/mnt/c`).

## More

- daoBase documentation: [daobase.readthedocs.io](https://daobase.readthedocs.io/en/latest/)
- daoTools documentation: [daotools.readthedocs.io](https://daotools.readthedocs.io/en/latest/)
