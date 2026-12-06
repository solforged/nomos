# Containerized Development (`devbox`)

`nomos` keeps project toolchains, untrusted builds, and coding agents inside isolated OCI containers while keeping trust roots strictly on the host.

## Runtime per OS

Enabled on any host with `nomos.containers.enable = true;`:

- **macOS (`nix-darwin`):** OrbStack (`orbstack` Homebrew cask), providing `docker`, `docker compose`, fast VirtioFS mounts, and optional Linux/NixOS VMs (`orb`).
- **NixOS:** Rootless Podman (`virtualisation.podman` with `dockerCompat = true`) + `podman-compose`.

Both platforms expose the same `docker` CLI, so `devbox` and project `Containerfile`s work identically everywhere.

## Trust Boundary

| Inside sandbox (`devbox`) | Stays on host only |
| --- | --- |
| Current repo mounted at `/workspace` | `~/.ssh` keys & YubiKey |
| Isolated cache volume at `/cache` | `~/.config/gh` & GitHub push access |
| Explicit `--env NAME` variables only | `sops` / `age` master keys |
| Unsigned local WIP commits (`git commit`) | `git sign` & `git push` / `jj git push` |

Every container runs with `--rm --cap-drop=ALL --security-opt=no-new-privileges`, as non-root `dev` (`uid 1000`), and never mounts the container socket.

## Usage

First time on a Mac, open **OrbStack.app** once to finish runtime setup, then build the shared base image:

```sh
devbox build --base
```

Inside any repository:

```sh
# Build project Containerfile/Dockerfile if present (builds base first if missing)
devbox build

# Drop into an isolated shell mounted only to this repo
devbox shell

# Run a one-off command, passing only an allowlisted env var
devbox run --env ANTHROPIC_API_KEY -- cargo test
```

## Per-Project `Containerfile` Example

Layer only the project's toolchain on top of `nomos-dev:base`:

```dockerfile
FROM nomos-dev:base
USER root
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv \
    && rm -rf /var/lib/apt/lists/*
USER dev
```

## Choosing Host or Sandbox

Each project declares its toolchain once in its own `flake.nix` devShell; trust decides where it runs:

| Tier | Runs on | Toolchain from |
| --- | --- | --- |
| Scratch scripts | Host | Global `python3` + `uv` (`uv run --with <pkg>`) |
| Trusted repos (`nomos`, your own code, Swift apps) | Host | Project devShell via `direnv` |
| Untrusted code or unattended agents | `devbox` | Project `Containerfile` |

Start a project devShell from a template, then allow it:

```sh
nix flake init -t nomos#python   # or node, rust
direnv allow
```
