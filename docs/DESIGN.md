# Design

## MAKO FG runs unmodified

MAKO FG's licence allows passing on its program, `mako-fg-host`, only
unmodified. The program is built for a common Linux layout: it asks for the
dynamic linker at `/lib64/ld-linux-x86-64.so.2`, which a NixOS system does not
have, and the usual Nix answer, rewriting that path inside the binary, would
modify it.

The package does not need to. The Renderer already handles a game that runs on
another dynamic linker than the one the program asks for: it starts the
program through the game's own linker, with the game's library search path
(`hostLauncher` in upstream's `engine/mako-backend/src/mako_fg.cpp`). A program
built by Nix is such a game, so on NixOS the Renderer starts `mako-fg-host`
through the Nix dynamic linker by itself. Where the game runs on the linker at
the path the program asks for, as upstream expects inside a runtime container,
the Renderer starts the program directly; no check here covers that case.

So the package installs the file as upstream publishes it and keeps the build
from touching it: it is left out of stripping, and nothing patches or wraps
it. Three checks hold this. One compares the installed program and model with
the downloaded release byte for byte. One starts the program the way the
Renderer does, through the dynamic linker of `mako-cli`, and requires it to
answer in the Renderer's protocol and to find a Vulkan device. One reads the
libraries the program declares and requires each in the library path it is
started with.

A 32-bit game is the other case: the program is 64-bit, so a 32-bit layer
cannot start it through the game's linker; see 32-bit games below.

## Libraries the layer opens by name

The Renderer links against none of the Vulkan loader, X11, XCB, Wayland or
vkd3d-shader. It opens them by name when a game needs them. Their directories
are added to the RUNPATH of the two layers, `mako-cli` and `mako-ui`, so the
lookup works in a process that has not loaded them already, and no wrapper
sets a library path that a game's child processes would inherit.

On an NVIDIA GPU the MAKO Overlay reads load, clock, temperature, power and
memory through NVIDIA's management library. Only the host's NVIDIA driver
carries it, so the directory NixOS links the driver's libraries into is added
to the same RUNPATH. Without the library those readings show as unavailable.

## Commands the scripts run

Upstream's scripts call their tools by name. Each command a script needs to
do its work runs from the store: the build rewrites the name into a store path
in upstream's file and fails when the text it rewrites is gone, and the
interpreter lines are the store's bash and Python. A game started by
`mako-launch` still gets the caller's `PATH`, so no wrapper puts a directory
there.

The rest stays with the session on purpose. `mako-launch` starts the game
command the caller gives it. `mako-vrr-lease` looks for `gamescopectl`,
`systemd-run` and `systemctl` and reports the Gamescope VRR override as
unavailable without them; they have to be the ones of the running Gamescope
and systemd. For a Flatpak game upstream looks for them in `/usr/bin` and
`/bin` alone, which NixOS leaves empty, so here the lease passes on its own
`PATH`. It runs on the host, and nothing of the game's environment gets in. `xprop` only reads and sets a window property, so it comes
from the store.

`mako-remote-play` replaces Steam's streaming client with a Python script
and first checks that its Python runs. Upstream names the system's
`/usr/bin/python3`, and for the client Steam starts in its runtime container
(`steamrt64`) runs it through `/lib64/ld-linux-x86-64.so.2` with the system's
library folders; NixOS has neither, so activation stopped at that check with
"Remote Play requires a working system Python 3.11 or newer". The package
names the store's Python, dynamic linker and C library there, and the store's
`env` and Python in the replacement script; the container's start script
tries the store's Python after the host's under `/run/host` and before the
container's own, upstream's two choices, which stay.

Steam on NixOS runs in nixpkgs' Steam environment, a bubblewrap container
that binds `/nix`, and `remote-play-runs-without-a-host` shows that the
store's loader, libraries and Python the module names run with nothing from
a host, so `/nix/store` is all a container must show. Whether Steam's own runtime container for the `steamrt64`
client also shows `/nix/store` is a question for a real machine; where it
does not, the start script falls back to upstream's choices and, finding no
Python, starts the original client without MAKO, as upstream does. Upstream
builds the Remote Play helper for x86_64 only.

## Vulkan headers

Upstream builds its packages against one pinned release of the Vulkan headers
and refuses older ones at configure. While nixpkgs is behind that release,
the temporary fix `vulkan-headers` hands the build
the pinned headers through upstream's own option. Qt brings nixpkgs' headers
into the build as well, which is why the option is used and the headers are
not a plain build input: as a build input they would be searched after Qt's.

## Upstream's tests

The build runs upstream's CTest suite, as upstream's own CI runs it on a
machine without a GPU: most of it tests the Renderer's own code against
fakes, and the rest checks upstream's scripts and generated files. It runs
one test at a time, as upstream's CI does. A test that fails gets two more
tries: about a dozen of them give a worker a few seconds of real time, which a
busy builder does not always have. One that fails three times stops the build.

Some tests start programs at fixed system paths the build sandbox does not
have, `/usr/bin/env`, `/bin/bash`, `/usr/bin/mv` or `/usr/bin/python3`, or
set `PATH` to `/usr/bin:/bin`. Before configuring, the build rewrites those
paths in the tests and their fixtures to the store's programs, listed in
`upstreamTestFixturesFromTheStore` in [package.nix](../package.nix), and
gives the scripts the tests run store interpreters. The same list corrects one
line of the Arch packaging test, which failed at random where `grep` quit
before `tar` had written its last line. A test that still fails
after that is left out, named in `upstreamTestsNotRun` with how it failed;
the build fails when upstream no longer registers a test named there.

## 32-bit games

On `x86_64-linux` the package carries upstream's 32-bit layers, made the way
nixpkgs makes a 32-bit Vulkan layer beside a 64-bit one: a second build of the
same source from the i686 package set, here of the two layers alone with the
flags upstream's packaging script gives its 32-bit build (`layers32Only`). It
takes the same Vulkan headers as the 64-bit build, so the temporary fix covers
both. The libraries it opens by name come from the i686 package set, and
NVIDIA's management library from `/run/opengl-driver-32`.

The libraries are copied into `lib32/` of the 64-bit package, not linked: the
Renderer looks for `mako-fg-host` in `lib/mako-fg/` beside the folder of its
own file after resolving links. Their manifests are upstream's `*.x86.json`,
which name the library relative to themselves and declare `library_arch` 32,
so a 32-bit game finds the layer in the same directories as a 64-bit one and
the Vulkan loader passes over the manifest of the other size.

Upstream's 32-bit layer starts the 64-bit `mako-fg-host` directly, which
needs `/lib64/ld-linux-x86-64.so.2`; a NixOS system has none outside Steam's
runtime, unless nix-ld provides it. The temporary fix `mako-fg-host-linker`
adds an option to upstream's build, `MAKO_FG_HOST_LINKER` with
`MAKO_FG_HOST_LIBRARY_PATH`, and the 32-bit build sets it to the store's
64-bit dynamic linker with the C library, the Vulkan loader and the driver
directory: the layer starts `mako-fg-host` through that linker when the file
exists and directly otherwise, as in a container that does not show the
store. Upstream's 64-bit layer already starts it through the game's linker.

## x86 games on aarch64-linux

The `aarch64-linux` package carries 64-bit Arm layers and no MAKO FG, whose
release has an x86_64 program only. An x86 game on an `aarch64-linux` host
runs under the FEX emulator, and whether it can use MAKO Renderer is a
question for a real machine; nothing here has run one. The open questions:

- Which Vulkan loader takes the game's layers? If FEX's Vulkan thunks hand
  the game's calls to the host's Arm loader, that loader would load this
  package's `aarch64-linux` layers. If the game's own x86 loader runs, it
  reads x86 manifests, which only the `x86_64-linux` package has, and for a
  32-bit game its `lib32/` layers.
- Does that loader see `/nix/store` and the `XDG_DATA_DIRS` or
  `VK_IMPLICIT_LAYER_PATH` that `mako-launch` sets?
- Do the x86_64 layers, built against the x86_64 package set, load under FEX
  with the x86 libraries their RUNPATH names, and does `mako-fg-host`,
  started through that set's dynamic linker, find a Vulkan device there?

`mako-launch` is a script the host's bash runs; it starts the game command
it is given, so the emulator has to come in with that command.

## What is left out of upstream's installation

Upstream's CMake rules install less than its release archive: the archive
also carries the 32-bit layers and a vkBasalt build, which upstream's own
packaging script adds and this package builds itself where they apply, as
described above and below. That script lists every file a complete release must
hold, and the package is held to the same list; each file it leaves out is
named with its reason in `upstreamReleaseFilesLeftOut` in
[package.nix](../package.nix).

`mako-installer` and its desktop entry install into and remove from the home
directory; upstream's own Arch package leaves them out for the same reason.

## Shaders

The Shaders feature runs MAKO's fork of vkBasalt after the Renderer.
Upstream's release script downloads a prebuilt archive of the fork, named
with its source commit in `engine/vkbasalt-release.json`, and stages it
privately: the libraries in `lib/vkbasalt/` and `lib32/vkbasalt/`, their
manifests in `share/mako-render/vulkan/vkbasalt.d/` with paths relative to
themselves, and `mako-shader-tool`, which `mako-ui` runs to list a shader's
parameters, beside `mako-ui`. `mako-launch` adds that directory and the layer
to the chain for one game when `ENABLE_VKBASALT=1` is set, and only when the
64-bit and the 32-bit library and manifest are all there.

This package builds the fork from source at that commit instead, from the
package set of the system and, beside the 32-bit layers, from the i686 one,
and runs its tests as the fork's release script does. The files land where
upstream stages them, so `mako-launch` and `mako-ui` find them unchanged;
nothing of it reaches the public layer directories.

Upstream's `mako-launch` turns Shaders on only when the 64-bit and the
32-bit vkBasalt are both installed, a condition that only reflects what
upstream ships: an installation without 32-bit layers, as on
`aarch64-linux`, could never use them. The temporary fix
`vkbasalt-without-32-bit-layer` requires the 32-bit pair only where a 32-bit
Renderer layer or part of a 32-bit vkBasalt is installed, so a 32-bit game
never gets an explicit layer list naming a vkBasalt it cannot load.

The fork is fetched inside the Renderer's source, at the commit the
Renderer's own pin names, into `vkbasalt/` beside upstream's tree. The
updater rewrites one source hash per release and refuses a second one, and a
separate pin of the fork could not follow the Renderer's tag; this way each
release brings its own vkBasalt commit and the one `hash` covers both.
