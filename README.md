# MAKO Renderer (Nix)

A Nix package of [MAKO Renderer](https://github.com/eugeniosegala/MAKO), a
Vulkan layer by Eugenio Segala that generates extra frames and scales the image
in Linux games. It is for people who run native Linux games, or Windows games
through Wine or Proton, on NixOS.

The flake builds for `x86_64-linux` and `aarch64-linux`, on nixos-unstable. The
build runs upstream's own test suite, and the checks load the layers into
Vulkan programs on a software driver and start the frame generation program.
Nothing in this repository runs it in a game or on a GPU, so no game or
graphics card is recorded here as tried.

## What you get

One package, `mako-renderer`, built from upstream source:

- Two Vulkan layers, one for frame generation and one for scaling. Both are
  implicit layers that stay off until a game is started with them. On
  `x86_64-linux` they come for 64-bit and for 32-bit games.
- `mako-launch`, upstream's launcher. It starts one game with the layers on.
- `mako-ui`, a graphical configuration program with per-game profiles.
- `mako-cli`, a command-line tool that validates the configuration and runs
  benchmarks.
- `mako-diagnostics`, `mako-remote-play` and `mako-vrr-lease`, upstream's
  helper scripts.
- On `x86_64-linux`, the Shaders feature: upstream's build of vkBasalt, built
  here from source, with its shaders and `mako-shader-tool`. `mako-launch`
  runs it after the Renderer for one game.

On `x86_64-linux` the package also holds MAKO FG, the default frame generation
model. It is a separate program that upstream publishes as a binary, and it is
installed exactly as published. On `aarch64-linux` there is no MAKO FG, because
upstream publishes it for x86_64 only.

[Lossless Scaling](https://store.steampowered.com/app/993090/Lossless_Scaling/)
is optional and not part of this flake. If you own it on Steam, MAKO Renderer
finds its `Lossless.dll` there and offers its models as well.

## Install

Add the flake:

```nix
{
  inputs.mako-nix = {
    url = "github:Daaboulex/mako-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

Then add the overlay, allow the package and install it:

```nix
{
  nixpkgs.overlays = [ inputs.mako-nix.overlays.default ];
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "mako-renderer" ];
  environment.systemPackages = [ pkgs.mako-renderer ];
}
```

On `x86_64-linux` the package is unfree because of MAKO FG, so nixpkgs refuses
it until you allow it. The second line allows only this package. Unfree is
about the licence, not the price: MAKO FG is free of charge for non-commercial
use.

To leave MAKO FG out and get a package under a free licence only:

```nix
{
  environment.systemPackages = [ (pkgs.mako-renderer.override { withMakoFg = false; }) ];
}
```

To try the programs without installing:

```bash
nix run github:Daaboulex/mako-nix
nix run github:Daaboulex/mako-nix#mako-cli -- --help
```

The first starts `mako-ui`, the second prints the help of `mako-cli`.

## Use

Start `mako-ui`, create a profile and add the game's executable to it. Then
choose frame generation, scaling or both for that profile.

Start the game through the launcher. In Steam, set the game's launch options
to:

```text
mako-launch %command%
```

Outside Steam, put the launcher in front of the command:

```bash
mako-launch your-game
```

`mako-ui` shows the launch option for the selected profile, with the
variables `mako-launch` reads for it, such as those that turn on Shaders or
MangoHud. It names `mako-launch` by its path in the Nix store, which changes
with every update; when you copy it, write `mako-launch` in place of that
path.

The profiles are saved in `~/.config/mako-render/conf.toml`. Upstream's
[configuration guide](https://github.com/eugeniosegala/MAKO/blob/main/engine/docs/CONFIGURATION.md)
explains every setting.

## Known limits

- MAKO FG starts for a 32-bit game only where `/lib64/ld-linux-x86-64.so.2`
  exists, as in Steam's runtime or with nix-ld. Elsewhere such a game needs
  the Lossless Scaling model for frame generation.
- On `aarch64-linux` there are no 32-bit layers.
- On `aarch64-linux` there is no MAKO FG. Frame generation there needs the
  Lossless Scaling model.
- On `aarch64-linux` there is no Shaders feature. `mako-launch` turns it on
  only with a 64-bit and a 32-bit x86 vkBasalt, so `ENABLE_VKBASALT=1` has no
  effect there.
- Native Steam Remote Play, which `mako-ui` turns on through
  `mako-remote-play`, does not turn on: it runs the system's
  `/usr/bin/python3` from inside Steam, and NixOS has none. Upstream builds it
  for `x86_64-linux` only.
- `mako-installer` is left out. It installs into the home directory, which the
  package replaces.

## When something does not work

Check the configuration first:

```bash
mako-cli validate
```

To run one game without the layer, keeping the rest of its command:

```bash
DISABLE_MAKO=1 mako-launch your-game
```

Upstream's
[troubleshooting guide](https://github.com/eugeniosegala/MAKO/blob/main/engine/docs/TROUBLESHOOTING.md)
covers games that start but show no generated frames.

## More

- [docs/DESIGN.md](docs/DESIGN.md): how MAKO FG runs on NixOS without being
  changed, where the layer finds the libraries it opens, how the 32-bit layers
  and the Shaders build are made, and which of upstream's files and tests are
  left out
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): building, the checks, how the
  pinned versions are updated
- [SECURITY.md](SECURITY.md): how to report a vulnerability

## License

The Nix packaging in this repository is [MIT](LICENSE).

MAKO Renderer is
[GPL-3.0-or-later](https://github.com/eugeniosegala/MAKO/blob/main/LICENSE.md).
MAKO FG has
[its own licence](https://github.com/eugeniosegala/MAKO/blob/main/engine/docs/mako-fg/LICENSE):
the model is CC BY-NC 4.0, and the program may be passed on unmodified, free
of charge and for non-commercial use only. MAKO's
[fork of vkBasalt](https://github.com/eugeniosegala/vkBasalt) is Zlib, with
its ReShade effect compiler under BSD-3-Clause. The package states each
licence of what it holds: all five on `x86_64-linux`, GPL-3.0-or-later alone
on `aarch64-linux`.
