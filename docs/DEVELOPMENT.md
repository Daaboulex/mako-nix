# Development

## Commands

| Command | What it does |
|---|---|
| `nix develop` | Enters the dev shell, which installs the pre-commit hooks |
| `nix flake check --no-eval-cache --all-systems` | Builds the package and runs every check for both systems |
| `nix build` | Builds the package for the system you are on |
| `nix fmt` | Formats the Nix files |

CI runs on every push to `main` and on pull requests, from
[.github/workflows/ci.yml](../.github/workflows/ci.yml).

## The checks this repository adds

They are defined in [tests.nix](../tests.nix), next to the shared checks that
come from the packaging standard, and travel with the package as
`mako-renderer.tests`.

| Check | What it requires |
|---|---|
| `installed-as-upstream-release` | Every file in `required_paths` of upstream's `engine/scripts/package-local.sh` is installed, except what `upstreamReleaseFilesLeftOut` in [package.nix](../package.nix) leaves out, which must be absent |
| `layer-manifests` | Every installed layer manifest names a library inside the package, by an absolute path or one relative to the manifest, that library is a Vulkan layer of the size its `library_arch` declares, and both layers are declared for 64-bit programs and, on `x86_64-linux`, for 32-bit ones |
| `loader-loads-layers` | On a software Vulkan driver, the Vulkan loader puts the layer into an instance with `ENABLE_MAKO=1` and through `mako-launch`, and leaves it out without either |
| `loader-loads-32-bit-layers` | On a 32-bit software Vulkan driver, the 32-bit Vulkan loader puts the 32-bit layer from `lib32/` into an instance of a 32-bit program with `ENABLE_MAKO=1` and through `mako-launch`, and leaves it out without either; with `ENABLE_VKBASALT=1`, `mako-launch` adds the 32-bit vkBasalt as well |
| `shaders-through-mako-launch` | With `ENABLE_VKBASALT=1`, `mako-launch` makes the Vulkan loader load the 64-bit vkBasalt from `lib/vkbasalt/` beside the Renderer, and without it leaves vkBasalt out |
| `config-file` | `mako-cli validate` accepts [tests/conf.toml](../tests/conf.toml) and rejects [tests/unsupported-version.toml](../tests/unsupported-version.toml) |
| `libraries-opened-by-name` | Every library name in the Renderer's source is found through the RUNPATH of the layers, `mako-cli` and `mako-ui` |
| `scripts-as-upstream` | Every script in `bin/` is named in `installedScripts` in [package.nix](../package.nix), starts with an interpreter in the store, and is upstream's file, with the package's source patches, below that line apart from the store paths named there; the Remote Play modules are upstream's apart from the store paths `remotePlayModules` names |
| `scripts-without-path` | `mako-launch`, `mako-diagnostics`, `mako-vrr-lease` and `mako-remote-play` run with nothing on `PATH`; on `x86_64-linux` this includes `mako-launch` reading a MangoHud `fps_limit` |
| `remote-play-runs-without-a-host` | The Remote Play module names its loader, libraries and Python in the store, and they run with an empty environment where no host Python or library directory exists |
| `fp16-converter-built-when-asked-for` | The package installs the licence of SPIRV-Tools, which upstream installs with the FP16 converter, exactly when `withLsfgFp16` is on |
| `builds-without-lsfg-fp16` | The package builds with `withLsfgFp16` off, and the check above holds for that build |
| `layers32-build-without-qt` | No 32-bit Qt reaches the build of the 32-bit layers, which build without `mako-ui` |
| `mako-fg-unmodified` | The installed MAKO FG program and model equal the downloaded release, and its licence and notices are installed |
| `mako-fg-host-libraries` | Every library `mako-fg-host` declares, and the Vulkan loader it opens, is in the library path it is started with |
| `mako-fg-host-starts` | `mako-fg-host`, started the way the Renderer starts it, answers in the Renderer's protocol and finds a Vulkan device |
| `mako-fg-host-starts-for-32-bit-games` | The Renderer's own MAKO FG code, from the 32-bit layer build and run in a 32-bit program, starts `mako-fg-host`, which answers and lists a Vulkan device |

The four MAKO FG checks, `loader-loads-32-bit-layers` and `layers32-build-without-qt` exist on `x86_64-linux` only.

`libraries-opened-by-name` does not look for `librenderdoc.so` or
`libvkbasalt.so`: the Renderer only asks whether a debugger or vkBasalt already
loaded them. For `libnvidia-ml.so.1`, which only NVIDIA's driver carries, it
requires the driver directory in the RUNPATH instead of the file.

The software driver cannot share a timeline semaphore between two processes,
so no check generates a frame. `mako-cli benchmark` with MAKO FG fails there
when it creates that semaphore, before it reaches MAKO FG.

## How the package is updated

A daily GitHub Actions workflow,
[.github/workflows/update.yml](../.github/workflows/update.yml), follows the
`render-v` releases of [eugeniosegala/MAKO](https://github.com/eugeniosegala/MAKO).
It rewrites `tag` and `hash` in [package.nix](../package.nix) and rebuilds. On
success it commits to `main`. On failure it opens an issue. What it follows is
declared in [.github/update.json](../.github/update.json). The source behind
`hash` also holds the vkBasalt fork at the commit the release's
`engine/vkbasalt-release.json` names, so a release that moves that pin moves
the fork with it.

MAKO FG is a separate download from
[Hugging Face](https://huggingface.co/eugeniosegala/MAKO-FG), pinned by version
and hash in [mako-fg.json](../mako-fg.json). The weekly Maintenance run points
that file at the newest release with `nix run .#after-lock-update` and builds
every check on it. When the Renderer and MAKO FG speak different protocol
versions, `mako-fg-host-starts` fails and names both.

## Temporary differences from nixpkgs

Each file under [overlays/](../overlays) carries one difference, its reason
and the condition under which the Maintenance workflow removes it.
