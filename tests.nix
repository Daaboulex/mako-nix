{
  lib,
  addDriverRunpath,
  binutils,
  coreutils,
  installedScripts,
  jq,
  layers32,
  mako-fg,
  mako-renderer,
  mesa,
  patchelf,
  python3,
  pkgsi686Linux,
  remotePlayModules,
  runCommand,
  runCommandCC,
  stdenv,
  upstreamReleaseFilesLeftOut,
  vulkan-headers,
  vulkan-tools,
  withLayer32,
  withLsfgFp16,
  withMakoFg,
  withShaders,
}:
let
  releaseFilesLeftOut = lib.concatStringsSep " " (
    lib.mapAttrsToList (
      pattern: reason: "[${lib.escapeShellArg pattern}]=${lib.escapeShellArg reason}"
    ) upstreamReleaseFilesLeftOut
  );
  scriptSources = lib.concatStringsSep " " (
    lib.mapAttrsToList (
      name: script: "[${lib.escapeShellArg name}]=${lib.escapeShellArg script.source}"
    ) installedScripts
  );
  softwareVulkan = ''
    export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    drivers=(${mesa}/share/vulkan/icd.d/lvp_icd.*.json)
    [ -f "''${drivers[0]}" ] || { echo "mesa ships no lavapipe driver manifest, so nothing here can open a Vulkan device"; exit 1; }
    export VK_DRIVER_FILES="''${drivers[0]}"
  '';
  librariesOnlyProbedWhenAlreadyLoaded = [
    "librenderdoc.so"
    "libvkbasalt.so"
  ];
  librariesOnlyTheHostDriverProvides = {
    "libnvidia-ml.so.1" =
      "NVIDIA's management library comes with NVIDIA's driver and must match the running kernel module";
  };
  layersDeclared = lib.concatMap (
    architecture:
    [
      "VK_LAYER_MAKO_render:${architecture}"
      "VK_LAYER_MAKO_spatial_scaling:${architecture}"
    ]
    ++ lib.optional withShaders "VK_LAYER_VKBASALT_post_processing:${architecture}"
  ) ([ "64" ] ++ lib.optional withLayer32 "32");
  patchedUpstream = ''
    cp -r --no-preserve=mode ${mako-renderer.src} upstream
    for patch in ${
      lib.concatMapStringsSep " " (patch: lib.escapeShellArg "${patch}") mako-renderer.patches
    }; do
      patch -p1 -d upstream -i "$patch"
    done
  '';
  insertedLayer = ''
    inserted() {
      sed -n "s/.*Insert instance layer \"$1\" (\(.*\))\$/\1/p" <<<"$2" | while IFS= read -r path; do
        realpath -m -- "$path"
      done
    }
  '';
  hostDriverDirectory = "${addDriverRunpath.driverLink}/lib";
  hostDriverDirectory32 = "${pkgsi686Linux.addDriverRunpath.driverLink}/lib";
  hostDriverLibraryReasons = lib.concatStringsSep " " (
    lib.mapAttrsToList (
      library: reason: "[${lib.escapeShellArg library}]=${lib.escapeShellArg reason}"
    ) librariesOnlyTheHostDriverProvides
  );
  librariesTheHostOpensByName = [ "libvulkan.so.1" ];
  sourcesThatNameLibraries = map (part: "${mako-renderer.src}/engine/${part}") [
    "mako-backend/src"
    "mako-cli/src"
    "mako-common/src"
    "mako-render/src"
    "mako-ui/src"
  ];
in
{
  layer-manifests =
    runCommand "mako-renderer-layer-manifests"
      {
        nativeBuildInputs = [
          binutils
          jq
        ];
      }
      ''
        declared=
        for manifest in ${mako-renderer}/share/vulkan/implicit_layer.d/*.json ${mako-renderer}/share/mako-render/vulkan/*/*.json; do
          named=$(jq -er '.layer.library_path' "$manifest")
          case "$named" in
            /*) library=$named ;;
            *) library=$(realpath -m -- "''${manifest%/*}/$named") ;;
          esac
          case "$library" in
            ${mako-renderer}/lib/* | ${mako-renderer}/lib32/*) ;;
            *) echo "$manifest names $named, which is not a library inside this package"; exit 1 ;;
          esac
          [ -f "$library" ] || { echo "$manifest names $named, which does not exist"; exit 1; }
          entry=$(jq -er '.layer.functions.vkGetInstanceProcAddr // "vkNegotiateLoaderLayerInterfaceVersion"' "$manifest")
          exported=$(nm -D --defined-only "$library")
          grep -qw -- "$entry" <<<"$exported" \
            || { echo "$library does not export $entry, the entry point $manifest gives the Vulkan loader"; exit 1; }
          architecture=$(jq -er '.layer.library_arch' "$manifest")
          class=$(od -An -t u1 -j 4 -N 1 "$library")
          case "$architecture:''${class// /}" in
            64:2 | 32:1) ;;
            *) echo "$manifest declares library_arch $architecture for $library, whose ELF class byte is ''${class// /}"; exit 1 ;;
          esac
          declared="$declared $(jq -er '.layer.name' "$manifest"):$architecture"
        done
        for wanted in ${toString layersDeclared}; do
          case " $declared " in
            *" $wanted "*) ;;
            *) echo "no installed manifest declares ''${wanted%:*} for ''${wanted##*:}-bit programs (found:$declared)"; exit 1 ;;
          esac
        done
        touch "$out"
      '';

  scripts-as-upstream = runCommand "mako-renderer-scripts-as-upstream" { } ''
    declare -A sources=(${scriptSources})
    for installed in ${mako-renderer}/bin/*; do
      [ "$(head -c 2 "$installed")" = "#!" ] || continue
      name=''${installed##*/}
      [ ! -e "${mako-renderer}/bin/.$name-wrapped" ] || continue
      [ -n "''${sources[$name]:-}" ] \
        || { echo "bin/$name is a script that installedScripts in package.nix does not name, so nothing here checks its interpreter or the commands it runs"; exit 1; }
    done
    ${patchedUpstream}
    ${lib.concatStrings (
      lib.mapAttrsToList (name: script: ''
        installed=${mako-renderer}/bin/${name}
        [ -f "$installed" ] || { echo "upstream's ${script.source} is not installed as bin/${name}"; exit 1; }
        read -r interpreter _ < <(head -n 1 "$installed")
        interpreter=''${interpreter#\#!}
        case "$interpreter" in
          ${builtins.storeDir}/*) ;;
          *) echo "bin/${name} starts with #!$interpreter, which is not a program in the store"; exit 1 ;;
        esac
        [ -x "$interpreter" ] || { echo "bin/${name} names $interpreter as its interpreter, which is not an executable file"; exit 1; }
        shipped=$(tail -n +2 upstream/${script.source})
        [ -n "$shipped" ] || { echo "upstream's ${script.source} is empty, so this check reads the wrong file"; exit 1; }
        body=$(tail -n +2 "$installed")
        ${lib.concatStrings (
          lib.mapAttrsToList (upstream: pinned: ''
            body=''${body//${lib.escapeShellArg pinned}/${lib.escapeShellArg upstream}}
          '') script.fromTheStore
        )}
        [ "$shipped" = "$body" ] \
          || { echo "bin/${name} differs from upstream's ${script.source}, with the package's source patches applied, below its interpreter line in more than the store paths of the commands installedScripts names"; exit 1; }
      '') installedScripts
    )}
    modules=${mako-renderer}/share/mako-render/mako_remote_play
    listed=0
    for installed in "$modules"/*.py; do
      name=''${installed##*/}
      shipped=$(cat "upstream/engine/scripts/mako_remote_play/$name")
      body=$(cat "$installed")
      case "$name" in
        ${lib.concatStrings (
          lib.mapAttrsToList (name: module: ''
            ${lib.escapeShellArg name})
              listed=$((listed + 1))
              ${lib.concatStrings (
                lib.mapAttrsToList (upstream: pinned: ''
                  body=''${body//${lib.escapeShellArg pinned}/${lib.escapeShellArg upstream}}
                '') module.fromTheStore
              )}
              ;;
          '') remotePlayModules
        )}
      esac
      [ "$shipped" = "$body" ] \
        || { echo "share/mako-render/mako_remote_play/$name differs from upstream's in more than the store paths remotePlayModules in package.nix names"; exit 1; }
    done
    [ "$listed" = ${toString (lib.length (lib.attrNames remotePlayModules))} ] \
      || { echo "of the modules remotePlayModules names, $listed are installed"; exit 1; }
    touch "$out"
  '';

  scripts-without-path =
    runCommand "mako-renderer-scripts-without-path" { nativeBuildInputs = [ jq ]; }
      ''
        export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$TMPDIR/empty"
        chmod 700 "$HOME" "$XDG_RUNTIME_DIR"
        without_path() { PATH="$TMPDIR/empty" "$@"; }
        bin=${mako-renderer}/bin

        answer=$(without_path "$bin/mako-launch" --check-mangohud 2>&1) \
          || { echo "$answer"; echo "with nothing on PATH, mako-launch --check-mangohud failed"; exit 1; }
        grep -q '"available"' <<<"$answer" \
          || { echo "$answer"; echo "mako-launch --check-mangohud did not say whether MangoHud is available"; exit 1; }
        answer=$(without_path "$bin/mako-launch" --help 2>&1) \
          || { echo "$answer"; echo "with nothing on PATH, mako-launch --help failed"; exit 1; }
        grep -q '^Usage: mako-launch' <<<"$answer" \
          || { echo "$answer"; echo "with nothing on PATH, mako-launch --help printed no usage"; exit 1; }
        answer=$(without_path "$bin/mako-launch" ${coreutils}/bin/printenv ENABLE_MAKO 2>&1) \
          || { echo "$answer"; echo "with nothing on PATH, mako-launch did not start its command"; exit 1; }
        [ "$answer" = 1 ] \
          || { echo "$answer"; echo "with nothing on PATH, mako-launch started its command without ENABLE_MAKO=1"; exit 1; }
        ${lib.optionalString stdenv.hostPlatform.isx86_64 ''
          layers=$TMPDIR/data/vulkan/implicit_layer.d
          mkdir -p "$layers"
          touch "$TMPDIR/libMangoHud.so"
          jq -n --arg library "$TMPDIR/libMangoHud.so" '{file_format_version: "1.0.0", layer: {
            name: "VK_LAYER_MANGOHUD_overlay_x86_64", type: "GLOBAL", library_path: $library,
            enable_environment: {MANGOHUD: "1"}, disable_environment: {DISABLE_MANGOHUD: "1"}}}' \
            >"$layers/MangoHud.x86_64.json"
          echo "fps_limit=60" >"$TMPDIR/MangoHud.conf"
          answer=$(XDG_DATA_DIRS="$TMPDIR/data" MANGOHUD=1 MANGOHUD_CONFIGFILE="$TMPDIR/MangoHud.conf" \
            without_path "$bin/mako-launch" ${coreutils}/bin/true 2>&1) \
            || { echo "$answer"; echo "with nothing on PATH, mako-launch with MangoHud failed"; exit 1; }
          grep -q 'MangoHud fps_limit is set' <<<"$answer" \
            || { echo "$answer"; echo "with nothing on PATH, mako-launch did not read the fps_limit of MANGOHUD_CONFIGFILE"; exit 1; }
        ''}

        log=$TMPDIR/present-diagnostics.log
        printf '%s\n' \
          'MAKO Renderer: present diagnostics: operation=launch-environment pid=1 proton_log=0' \
          'MAKO Renderer: render layer active; check' >"$log"
        answer=$(without_path "$bin/mako-diagnostics" --log "$log" all 2>&1) \
          || { echo "$answer"; echo "with nothing on PATH, mako-diagnostics failed"; exit 1; }
        grep -qF 'MAKO Renderer: render layer active; check' <<<"$answer" \
          || { echo "$answer"; echo "with nothing on PATH, mako-diagnostics left out a line of its log"; exit 1; }

        answer=$(without_path "$bin/mako-vrr-lease" 1 1 1 1 1 2>&1) \
          || { echo "$answer"; echo "with nothing on PATH, mako-vrr-lease failed"; exit 1; }
        grep -q 'decision=gamescope-display-unavailable' <<<"$answer" \
          || { echo "$answer"; echo "with nothing on PATH, mako-vrr-lease did not decide"; exit 1; }
        ${python3.interpreter} -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' \
          "$XDG_RUNTIME_DIR/gamescope-0"
        mkdir "$TMPDIR/session"
        ln -s ${coreutils}/bin/true "$TMPDIR/session/gamescopectl"
        answer=$(GAMESCOPE_WAYLAND_DISPLAY=gamescope-0 PATH="$TMPDIR/session" \
          "$bin/mako-vrr-lease" --start $$ token 2>&1) || true
        grep -q 'systemd-run is missing' <<<"$answer" \
          || { echo "$answer"; echo "in a Gamescope session without xprop, mako-vrr-lease did not get as far as systemd-run"; exit 1; }

        status=0
        answer=$(without_path "$bin/mako-remote-play" status 2>"$TMPDIR/remote-play.err") || status=$?
        [ "$status" -le 1 ] || { cat "$TMPDIR/remote-play.err"; echo "with nothing on PATH, mako-remote-play status exited $status"; exit 1; }
        [ "$(jq -r 'has("success")' <<<"$answer")" = true ] \
          || { echo "$answer"; cat "$TMPDIR/remote-play.err"; echo "with nothing on PATH, mako-remote-play status printed no status"; exit 1; }
        touch "$out"
      '';

  installed-as-upstream-release = runCommand "mako-renderer-installed-as-upstream-release" { } ''
    release=$(awk '
      /^[[:space:]]*required_paths[+]?=[(]$/ { inside = 1; next }
      inside && /^[[:space:]]*[)]/ { inside = 0 }
      inside && match($0, /"[^"]+"/) { print substr($0, RSTART + 1, RLENGTH - 2) }
    ' ${mako-renderer.src}/engine/scripts/package-local.sh)
    [ -n "$release" ] || { echo "engine/scripts/package-local.sh lists no required_paths, so this check reads the wrong file"; exit 1; }
    declare -A leftOut=(${releaseFilesLeftOut})
    declare -A matched=()
    wrong=0
    while IFS= read -r path; do
      reason=
      for pattern in "''${!leftOut[@]}"; do
        case "$path" in
          $pattern)
            reason=''${leftOut[$pattern]}
            matched[$pattern]=1
            ;;
        esac
      done
      if [ -n "$reason" ]; then
        if [ -e "${mako-renderer}/$path" ]; then
          echo "$path is installed although upstreamReleaseFilesLeftOut leaves it out: $reason"
          wrong=1
        fi
      elif [ ! -e "${mako-renderer}/$path" ]; then
        echo "upstream's release installs $path and this package does not, and upstreamReleaseFilesLeftOut in package.nix gives no reason"
        wrong=1
      fi
    done <<<"$release"
    for pattern in "''${!leftOut[@]}"; do
      [ -n "''${matched[$pattern]:-}" ] || {
        echo "upstreamReleaseFilesLeftOut leaves out $pattern, which matches nothing upstream's release installs"
        wrong=1
      }
    done
    [ "$wrong" = 0 ] || exit 1
    touch "$out"
  '';

  fp16-converter-built-when-asked-for =
    runCommand "mako-renderer-fp16-converter-built-when-asked-for" { }
      ''
        licence=${mako-renderer}/share/doc/mako-render/spirv-tools/LICENSE
        built=false
        if [ -e "$licence" ]; then built=true; fi
        [ "$built" = ${lib.boolToString withLsfgFp16} ] \
          || { echo "withLsfgFp16 is ${lib.boolToString withLsfgFp16}, and SPIRV-Tools' licence, which upstream installs with the converter, says built: $built"; exit 1; }
        touch "$out"
      '';

  loader-loads-layers =
    runCommand "mako-renderer-loader-loads-layers" { nativeBuildInputs = [ vulkan-tools ]; }
      ''
        ${softwareVulkan}
        export VK_LOADER_DEBUG=layer
        library=${mako-renderer}/lib/libmako-render.so

        export XDG_DATA_DIRS=${mako-renderer}/share
        inserted="Insert instance layer \"VK_LAYER_MAKO_render\" ($library)"
        asked=$(ENABLE_MAKO=1 vulkaninfo --summary 2>&1)
        grep -qF "$inserted" <<<"$asked" \
          || { echo "$asked"; echo "with ENABLE_MAKO=1 the Vulkan loader did not load $library from the public manifest directory"; exit 1; }
        unasked=$(vulkaninfo --summary 2>&1)
        if grep -qF "Insert instance layer \"VK_LAYER_MAKO_render\"" <<<"$unasked"; then
          echo "$unasked"
          echo "the Vulkan loader put VK_LAYER_MAKO_render into an instance without ENABLE_MAKO=1"
          exit 1
        fi

        unset XDG_DATA_DIRS
        launched=$(${mako-renderer}/bin/mako-launch vulkaninfo --summary 2>&1)
        grep -qF "$inserted" <<<"$launched" \
          || { echo "$launched"; echo "mako-launch did not make the Vulkan loader load $library from its private manifest directory"; exit 1; }
        touch "$out"
      '';

  config-file = runCommand "mako-renderer-config-file" { } ''
    ${mako-renderer}/bin/mako-cli validate --config ${./tests/conf.toml}
    if ${mako-renderer}/bin/mako-cli validate --config ${./tests/unsupported-version.toml}; then
      echo "mako-cli validate accepted a file of an unsupported version, so its verdict on the sample means nothing"
      exit 1
    fi
    touch "$out"
  '';

  libraries-opened-by-name =
    runCommand "mako-renderer-libraries-opened-by-name" { nativeBuildInputs = [ patchelf ]; }
      ''
        named=$(grep -rhoE '"lib[A-Za-z0-9_+-]+\.so(\.[0-9]+)*"' ${lib.escapeShellArgs sourcesThatNameLibraries})
        named=$(tr -d '"' <<<"$named" | sort -u)
        [ -n "$named" ] || { echo "the source names no library, so this check reads the wrong files"; exit 1; }
        declare -A hostDriverLibraries=(${hostDriverLibraryReasons})
        missing=0
        for binary in lib/libmako-render.so lib/libmako-render-scaling.so bin/mako-cli bin/.mako-ui-wrapped ${lib.optionalString withLayer32 "lib32/libmako-render.so lib32/libmako-render-scaling.so"}; do
          case "$binary" in
            ${lib.optionalString withLayer32 ''
              lib32/*)
                driverDirectory=${hostDriverDirectory32}
                ownDirectory=${mako-renderer}/lib32
                ;;
            ''}
            *)
              driverDirectory=${hostDriverDirectory}
              ownDirectory=${mako-renderer}/lib
              ;;
          esac
          runpath=$(patchelf --print-rpath "${mako-renderer}/$binary")
          IFS=: read -ra directories <<<"$runpath:$ownDirectory"
          for library in $named; do
            case " ${toString librariesOnlyProbedWhenAlreadyLoaded} " in
              *" $library "*) continue ;;
            esac
            if [ -n "''${hostDriverLibraries[$library]:-}" ]; then
              case ":$runpath:" in
                *":$driverDirectory:"*) ;;
                *)
                  echo "$binary opens $library by name and its RUNPATH lacks $driverDirectory, the only directory that can hold it: ''${hostDriverLibraries[$library]}"
                  missing=1
                  ;;
              esac
              continue
            fi
            found=
            for directory in "''${directories[@]}"; do
              if [ -e "$directory/$library" ]; then found=$directory; fi
            done
            if [ -z "$found" ]; then
              echo "$binary opens $library by name and no directory of its RUNPATH holds it"
              missing=1
            fi
          done
        done
        [ "$missing" = 0 ] || exit 1
        touch "$out"
      '';
}
// lib.optionalAttrs withShaders {
  shaders-through-mako-launch =
    runCommand "mako-renderer-shaders-through-mako-launch" { nativeBuildInputs = [ vulkan-tools ]; }
      ''
        ${softwareVulkan}
        export VK_LOADER_DEBUG=layer
        ${insertedLayer}
        library=${mako-renderer}/lib/libmako-render.so
        shader=${mako-renderer}/lib/vkbasalt/libvkbasalt.so

        plain=$(${mako-renderer}/bin/mako-launch vulkaninfo --summary 2>&1)
        [ -z "$(inserted VK_LAYER_VKBASALT_post_processing "$plain")" ] \
          || { echo "$plain"; echo "mako-launch put vkBasalt into an instance without ENABLE_VKBASALT=1"; exit 1; }
        shaded=$(ENABLE_VKBASALT=1 ${mako-renderer}/bin/mako-launch vulkaninfo --summary 2>&1)
        [ "$(inserted VK_LAYER_VKBASALT_post_processing "$shaded")" = "$shader" ] \
          || { echo "$shaded"; echo "with ENABLE_VKBASALT=1 mako-launch did not make the Vulkan loader load $shader from its private manifest directory"; exit 1; }
        [ "$(inserted VK_LAYER_MAKO_render "$shaded")" = "$library" ] \
          || { echo "$shaded"; echo "with ENABLE_VKBASALT=1 mako-launch left $library out of the instance"; exit 1; }
        touch "$out"
      '';
}
// lib.optionalAttrs withLayer32 {
  layers32-build-without-qt =
    let
      qt = lib.filter (input: builtins.match ".*/[a-z0-9]*-qt[a-z0-9]*-[0-9].*" input != null) (
        lib.attrNames (builtins.getContext (builtins.toJSON layers32.drvAttrs))
      );
    in
    runCommand "mako-renderer-layers32-build-without-qt" { } ''
      ${lib.optionalString (qt != [ ]) ''
        printf '%s\n' ${lib.escapeShellArgs qt}
        echo "the 32-bit layers build without mako-ui, so no 32-bit Qt may reach their build; the inputs above do"
        exit 1
      ''}
      touch "$out"
    '';
  loader-loads-32-bit-layers =
    pkgsi686Linux.runCommandCC "mako-renderer-loader-loads-32-bit-layers"
      {
        buildInputs = [
          pkgsi686Linux.vulkan-headers
          pkgsi686Linux.vulkan-loader
        ];
      }
      ''
        export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
        drivers=(${pkgsi686Linux.mesa}/share/vulkan/icd.d/lvp_icd.*.json)
        [ -f "''${drivers[0]}" ] || { echo "the 32-bit mesa ships no lavapipe driver manifest, so nothing here can create a 32-bit Vulkan instance"; exit 1; }
        export VK_DRIVER_FILES="''${drivers[0]}" VK_LOADER_DEBUG=layer
        $CC ${./tests/create-instance.c} -lvulkan -o create-instance
        class=$(od -An -t u1 -j 4 -N 1 create-instance)
        [ "''${class// /}" = 1 ] || { echo "the program built to load the 32-bit layers is not a 32-bit program"; exit 1; }
        library=${mako-renderer}/lib32/libmako-render.so
        ${insertedLayer}

        export XDG_DATA_DIRS=${mako-renderer}/share
        asked=$(ENABLE_MAKO=1 ./create-instance 2>&1) \
          || { echo "$asked"; echo "with ENABLE_MAKO=1 a 32-bit program could not create a Vulkan instance"; exit 1; }
        [ "$(inserted VK_LAYER_MAKO_render "$asked")" = "$library" ] \
          || { echo "$asked"; echo "with ENABLE_MAKO=1 the 32-bit Vulkan loader did not load $library from the public manifest directory"; exit 1; }
        unasked=$(./create-instance 2>&1) \
          || { echo "$unasked"; echo "a 32-bit program could not create a Vulkan instance"; exit 1; }
        [ -z "$(inserted VK_LAYER_MAKO_render "$unasked")" ] \
          || { echo "$unasked"; echo "the 32-bit Vulkan loader put VK_LAYER_MAKO_render into an instance without ENABLE_MAKO=1"; exit 1; }

        unset XDG_DATA_DIRS
        launched=$(${mako-renderer}/bin/mako-launch ./create-instance 2>&1) \
          || { echo "$launched"; echo "a 32-bit program started by mako-launch could not create a Vulkan instance"; exit 1; }
        [ "$(inserted VK_LAYER_MAKO_render "$launched")" = "$library" ] \
          || { echo "$launched"; echo "mako-launch did not make the 32-bit Vulkan loader load $library from its private manifest directory"; exit 1; }
        ${lib.optionalString withShaders ''
          shader=${mako-renderer}/lib32/vkbasalt/libvkbasalt.so
          [ -z "$(inserted VK_LAYER_VKBASALT_post_processing "$launched")" ] \
            || { echo "$launched"; echo "mako-launch put vkBasalt into a 32-bit instance without ENABLE_VKBASALT=1"; exit 1; }
          shaded=$(ENABLE_VKBASALT=1 ${mako-renderer}/bin/mako-launch ./create-instance 2>&1) \
            || { echo "$shaded"; echo "with ENABLE_VKBASALT=1 a 32-bit program started by mako-launch could not create a Vulkan instance"; exit 1; }
          [ "$(inserted VK_LAYER_VKBASALT_post_processing "$shaded")" = "$shader" ] \
            || { echo "$shaded"; echo "with ENABLE_VKBASALT=1 mako-launch did not make the 32-bit Vulkan loader load $shader"; exit 1; }
          [ "$(inserted VK_LAYER_MAKO_render "$shaded")" = "$library" ] \
            || { echo "$shaded"; echo "with ENABLE_VKBASALT=1 mako-launch left $library out of the 32-bit instance"; exit 1; }
        ''}
        touch "$out"
      '';
}
// lib.optionalAttrs withMakoFg {
  mako-fg-unmodified =
    runCommand "mako-renderer-mako-fg-unmodified" { nativeBuildInputs = [ jq ]; }
      ''
        release=${mako-fg.release}
        installed=${mako-renderer}/lib/mako-fg
        cmp "$release/runtime/x64/bin/mako-fg-host" "$installed/mako-fg-host"
        for file in "$release"/model/*; do
          cmp "$file" "$installed/model/''${file##*/}"
        done
        expected=$(jq -er '.files[] | select(.name == "runtime/x64/bin/mako-fg-host") | .sha256' "$release/MANIFEST.json")
        actual=$(sha256sum "$installed/mako-fg-host")
        [ "''${actual%% *}" = "$expected" ] \
          || { echo "the installed mako-fg-host is ''${actual%% *}; the release's MANIFEST.json says $expected"; exit 1; }
        for notice in LICENSE THIRD_PARTY_NOTICES; do
          [ -s "${mako-renderer}/share/doc/mako-render/mako-fg/$notice" ] \
            || { echo "MAKO FG's $notice is not installed beside it; its licence requires that file with every copy"; exit 1; }
        done
        touch "$out"
      '';

  mako-fg-host-libraries =
    runCommand "mako-renderer-mako-fg-host-libraries" { nativeBuildInputs = [ patchelf ]; }
      ''
        host=${mako-renderer}/lib/mako-fg/mako-fg-host
        starter=${mako-renderer}/bin/mako-cli
        linker=$(patchelf --print-interpreter "$starter")
        IFS=: read -ra directories <<<"$(patchelf --print-rpath "$starter"):''${linker%/*}"
        needed=$(patchelf --print-needed "$host")
        [ -n "$needed" ] || { echo "$host declares no needed library, so this check reads the wrong file"; exit 1; }
        missing=0
        for library in $needed ${toString librariesTheHostOpensByName}; do
          found=
          for directory in "''${directories[@]}"; do
            if [ -e "$directory/$library" ]; then found=$directory; fi
          done
          if [ -z "$found" ]; then
            echo "mako-fg-host needs $library and the library path it is started with from mako-cli does not hold it"
            missing=1
          fi
        done
        [ "$missing" = 0 ] || exit 1
        touch "$out"
      '';
  mako-fg-host-starts =
    runCommandCC "mako-renderer-mako-fg-host-starts" { nativeBuildInputs = [ patchelf ]; }
      ''
        ${softwareVulkan}
        $CXX -std=c++20 -I ${mako-renderer.src}/engine/mako-backend/src ${./tests/mako-fg-host-handshake.cpp} -o handshake
        starter=${mako-renderer}/bin/mako-cli
        ./handshake "$(patchelf --print-interpreter "$starter")" "$(patchelf --print-rpath "$starter")" ${mako-renderer}/lib/mako-fg/mako-fg-host
        touch "$out"
      '';
}
// lib.optionalAttrs (withMakoFg && withLayer32) {
  mako-fg-host-starts-for-32-bit-games =
    pkgsi686Linux.runCommandWith
      {
        name = "mako-renderer-mako-fg-host-starts-for-32-bit-games";
        stdenv = pkgsi686Linux.clangStdenv;
        derivationArgs.nativeBuildInputs = [ pkgsi686Linux.patchelf ];
      }
      ''
        ${softwareVulkan}
        engine=${mako-renderer.src}/engine
        $CXX -std=c++20 -DMAKO_FG=1 -I ${vulkan-headers}/include \
          -I "$engine/mako-backend/src" -I "$engine/mako-backend/include" -I "$engine/mako-common/include" \
          ${./tests/start-mako-fg-host.cpp} ${layers32}/lib32/libmako-backend.a ${layers32}/lib32/libmako-common.a \
          ${lib.optionalString withLsfgFp16 "${layers32}/lib32/libSPIRV-Tools-opt.a ${layers32}/lib32/libSPIRV-Tools.a"} \
          -ldl -pthread -o start-mako-fg-host
        class=$(od -An -t u1 -j 4 -N 1 start-mako-fg-host)
        [ "''${class// /}" = 1 ] || { echo "the program built from the 32-bit layer's MAKO FG code is not a 32-bit program"; exit 1; }
        host=${mako-renderer}/lib/mako-fg/mako-fg-host
        echo "mako-fg-host asks for the dynamic linker $(patchelf --print-interpreter "$host")"
        if [ -e /lib64/ld-linux-x86-64.so.2 ]; then
          echo "/lib64/ld-linux-x86-64.so.2 exists here"
        else
          echo "/lib64/ld-linux-x86-64.so.2 does not exist here, as on a NixOS system outside Steam's runtime"
        fi
        echo "the Vulkan driver mako-fg-host is given: $VK_DRIVER_FILES"
        MAKO_FG_HOST=$host ./start-mako-fg-host
        touch "$out"
      '';
}
// {
  remote-play-runs-without-a-host = runCommand "mako-renderer-remote-play-runs-without-a-host" { } ''
    core=${mako-renderer}/share/mako-render/mako_remote_play/remote_play_core.py
    python=$(sed -n 's/^HOST_PYTHON = "\(.*\)"$/\1/p' "$core")
    loader=$(sed -n 's/^HOST_LOADER = "\(.*\)"$/\1/p' "$core")
    libraries=$(sed -n 's/^HOST_LIBRARIES = ("\(.*\)",)$/\1/p' "$core")
    [ -n "$python" ] && [ -n "$loader" ] && [ -n "$libraries" ] \
      || { echo "$core names no single HOST_PYTHON, HOST_LOADER and HOST_LIBRARIES, so this check reads the wrong file"; exit 1; }
    for path in "$python" "$loader" "$libraries"; do
      case $path in
      /nix/store/*) ;;
      *) echo "$core names $path, a host path that a Steam runtime container does not carry"; exit 1 ;;
      esac
    done
    for host in /usr/bin/python3 /usr/lib /lib64; do
      [ ! -e "$host" ] || { echo "$host exists here, so a run here cannot show that the module needs nothing from a host"; exit 1; }
    done
    env -i "$loader" --library-path "$libraries" "$python" -I -c 'import fcntl, hashlib, tomllib; assert hasattr(hashlib, "file_digest")' \
      || { echo "the store loader, libraries and Python the Remote Play module names do not run on their own"; exit 1; }
    touch "$out"
  '';
}
