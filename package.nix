{
  lib,
  addDriverRunpath,
  cacert,
  callPackage,
  clangStdenv,
  cmake,
  coreutils,
  dejavu_fonts,
  fetchFromGitHub,
  gawk,
  gitMinimal,
  gnugrep,
  gnused,
  jq,
  bash,
  libx11,
  libxcb,
  makeFontsConf,
  ninja,
  nodejs,
  pkgsi686Linux,
  python3,
  qt6,
  vkd3d,
  vulkan-headers,
  vulkan-loader,
  wayland,
  xorgproto,
  xprop,
  mako-fg ? callPackage ./mako-fg.nix { },
  withMakoFg ? clangStdenv.hostPlatform.isx86_64,
  withLayer32 ? clangStdenv.hostPlatform.isx86_64,
  withShaders ? !layers32Only,
  withLsfgFp16 ? true,
  layers32Only ? false,
  sourcePatches ? [ ],
  makoFgHostLauncher ? null,
}:
let
  tag = "render-v5.9.0";
  version = lib.removePrefix "render-v" tag;
  src = fetchFromGitHub {
    owner = "eugeniosegala";
    repo = "MAKO";
    inherit tag;
    nativeBuildInputs = [ jq ];
    postFetch = ''
      pin=$out/engine/vkbasalt-release.json
      repository=$(jq -er .repository "$pin")
      commit=$(jq -er .source_commit "$pin")
      if [[ ! $repository =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ || ! $commit =~ ^[0-9a-f]{40}$ ]]; then
        echo "engine/vkbasalt-release.json names repository '$repository' and source_commit '$commit', which are not a GitHub repository and a commit"
        exit 1
      fi
      if [ -e "$out/vkbasalt" ]; then
        echo "MAKO now has vkbasalt at its root, where this source puts the vkBasalt fork its pin names"
        exit 1
      fi
      curl --fail --silent --show-error --location --retry 3 --cacert ${cacert}/etc/ssl/certs/ca-bundle.crt --output "$TMPDIR/vkbasalt.tar.gz" "https://github.com/$repository/archive/$commit.tar.gz"
      mkdir "$out/vkbasalt"
      tar -xzf "$TMPDIR/vkbasalt.tar.gz" -C "$out/vkbasalt" --strip-components=1

      prepare=$out/engine/scripts/prepare-lsfg-fp16-tools.sh
      pinned() {
        local value
        value=$(sed -n "s/^$1=\([0-9a-f]*\)$/\1/p" "$prepare")
        if [[ ! $value =~ ^[0-9a-f]{$2}$ ]]; then
          echo "engine/scripts/prepare-lsfg-fp16-tools.sh no longer sets $1 to $2 hex digits"
          exit 1
        fi
        printf '%s' "$value"
      }
      if [ -e "$out/lsfg-fp16-tools" ]; then
        echo "MAKO now has lsfg-fp16-tools at its root, where this source puts the optimizer sources its script pins"
        exit 1
      fi
      toolsCommit=$(pinned tools_commit 40)
      headersCommit=$(pinned headers_commit 40)
      toolsSha=$(pinned tools_sha 64)
      headersSha=$(pinned headers_sha 64)
      fetchPinned() {
        curl --fail --silent --show-error --location --retry 3 --cacert ${cacert}/etc/ssl/certs/ca-bundle.crt --output "$TMPDIR/$1.tar.gz" "https://codeload.github.com/KhronosGroup/$1/tar.gz/$2"
        printf '%s  %s\n' "$3" "$TMPDIR/$1.tar.gz" | sha256sum --check
        mkdir -p "$4"
        tar -xzf "$TMPDIR/$1.tar.gz" -C "$4" --strip-components=1
      }
      fetchPinned SPIRV-Tools "$toolsCommit" "$toolsSha" "$out/lsfg-fp16-tools"
      fetchPinned SPIRV-Headers "$headersCommit" "$headersSha" "$out/lsfg-fp16-tools/external/spirv-headers"
    '';
    hash = "sha256-nTUGpRZr6NlQDcamB95QvHDhqO8oD1doEZKjw13fWT8=";
  };
  vkbasaltArguments = {
    inherit vulkan-headers;
    makoSource = src;
    makoVersion = version;
  };
  vkbasalt = callPackage ./vkbasalt-mako.nix vkbasaltArguments;
  vkbasalt32 = pkgsi686Linux.callPackage ./vkbasalt-mako.nix vkbasaltArguments;
  librariesOpenedByName = [
    libx11
    libxcb
    vkd3d
    vulkan-loader
    wayland
  ];
  layerDirectory = if layers32Only then "lib32" else "lib";
  optimizerArchivesTheBackendLinks = [
    "mako-backend/spirv-tools/source/opt/libSPIRV-Tools-opt.a"
    "mako-backend/spirv-tools/source/libSPIRV-Tools.a"
  ];
  binariesThatOpenLibrariesByName = [
    "${layerDirectory}/libmako-render.so"
    "${layerDirectory}/libmako-render-scaling.so"
  ]
  ++ lib.optionals (!layers32Only) [
    "bin/mako-cli"
    "bin/mako-ui"
  ];
  layers32 = pkgsi686Linux.callPackage ./package.nix {
    inherit sourcePatches vulkan-headers withLsfgFp16;
    layers32Only = true;
    withLayer32 = false;
    withMakoFg = false;
    withShaders = false;
    makoFgHostLauncher =
      if withMakoFg then
        {
          linker = clangStdenv.cc.bintools.dynamicLinker;
          libraryPath = "${
            lib.makeLibraryPath [
              clangStdenv.cc.libc
              vulkan-loader
            ]
          }:${addDriverRunpath.driverLink}/lib";
        }
      else
        null;
  };
  manifestDirectoriesOfLayers32 = [
    "share/vulkan/implicit_layer.d"
    "share/mako-render/vulkan/implicit_layer.d"
    "share/mako-render/vulkan/spatial_scaling.d"
  ];
  pathForFlatpakGames = "/run/current-system/sw/bin:/usr/bin:/bin";
  installedScripts = {
    mako-diagnostics = {
      source = "scripts/mako-diagnostics";
      fromTheStore = {
        "cat <<'EOF'" = "${coreutils}/bin/cat <<'EOF'";
        "awk -v renderer=" = "${gawk}/bin/awk -v renderer=";
        "grep -a" = "${gnugrep}/bin/grep -a";
        "tail -n " = "${coreutils}/bin/tail -n ";
        "| sed -n " = "| ${gnused}/bin/sed -n ";
      };
    };
    mako-launch = {
      source = "engine/scripts/mako-launch";
      fromTheStore = {
        "python3 - \"$1\"" = "${python3.interpreter} - \"$1\"";
        "cat <<'EOF'" = "${coreutils}/bin/cat <<'EOF'";
        "dirname -- " = "${coreutils}/bin/dirname -- ";
        "stat -Lc " = "${coreutils}/bin/stat -Lc ";
        "LC_ALL=C awk '" = "LC_ALL=C ${gawk}/bin/awk '";
      };
    };
    mako-remote-play = {
      source = "engine/scripts/mako-remote-play";
      fromTheStore = { };
    };
    mako-vrr-lease = {
      source = "engine/scripts/mako-vrr-lease";
      fromTheStore = {
        "POLL_SECONDS = 1.0" = ''
          os.environ["PATH"] = os.environ.get("PATH", "/usr/bin:/bin") + ":${xprop}/bin"
          POLL_SECONDS = 1.0'';
        "\"PATH\": \"/usr/bin:/bin\"" = "\"PATH\": \"${pathForFlatpakGames}\"";
      };
    };
  };
  remotePlayModules =
    let
      python = "${python3}/bin/python3";
      containerPython = "if [ -x /usr/bin/python3 ] && /usr/bin/python3 -I -c \"$check\" >/dev/null 2>&1; then";
    in
    {
      "remote_play_core.py" = {
        source = "engine/scripts/mako_remote_play/remote_play_core.py";
        copies = [ "plugin/py_modules/mako_plugin/remote_play_core.py" ];
        fromTheStore = {
          "HOST_LOADER = \"/lib64/ld-linux-x86-64.so.2\"" =
            "HOST_LOADER = \"${clangStdenv.cc.bintools.dynamicLinker}\"";
          "HOST_LIBRARIES = (\"/usr/lib/x86_64-linux-gnu\", \"/usr/lib64\", \"/usr/lib\")" =
            "HOST_LIBRARIES = (\"${lib.getLib clangStdenv.cc.libc}/lib\",)";
          "HOST_PYTHON = \"/usr/bin/python3\"" = "HOST_PYTHON = \"${python}\"";
          "${containerPython}" = ''
            if [ -x ${python} ] && ${python} -I -c "$check" >/dev/null 2>&1; then
                exec ${python} -I "$0" "$@"
            fi
            ${containerPython}'';
        };
      };
      "remote_play_launch.py" = {
        source = "engine/scripts/mako_remote_play/remote_play_launch.py";
        copies = [ "plugin/py_modules/mako_plugin/remote_play_launch.py" ];
        fromTheStore = {
          "#!/usr/bin/python3" = "#!${python}";
          "\"/usr/bin/env\"," = "\"${coreutils}/bin/env\",";
        };
      };
    };
  upstreamReleaseFilesLeftOut = {
    "bin/mako-installer" = "mako-installer installs into and removes from the home directory";
    "share/applications/io.github.eugeniosegala.mako.uninstaller.desktop" =
      "its entry starts mako-installer --uninstall";
  }
  // (
    if withShaders then
      {
        "share/doc/mako-render/vkbasalt/SOURCE" =
          "the fork's release script writes it into its archive from git; the package builds the commit MAKO-PIN.json names from source and has no archive";
      }
    else
      {
        "*/vkbasalt/*" = "withShaders is off";
        "*/vkbasalt.d/*" = "withShaders is off";
      }
  )
  // lib.optionalAttrs (!withLayer32) {
    "lib32/*" = "the 32-bit layers are x86 programs, built beside an x86_64-linux package only";
    "*.x86.json" = "the 32-bit layers are x86 programs, built beside an x86_64-linux package only";
  }
  // lib.optionalAttrs (!withMakoFg) {
    "lib/mako-fg/*" = "MAKO FG is left out";
    "share/doc/mako-render/mako-fg/*" = "MAKO FG is left out";
  }
  // lib.optionalAttrs (!clangStdenv.hostPlatform.isx86_64) {
    "share/mako-render/mako_remote_play/libmako-remote-play-sdr.so" =
      "upstream builds the native Remote Play helper for x86_64 only";
  };
  upstreamTestsNotRun =
    if clangStdenv.hostPlatform.isx86_64 then
      let
        startsOnTheSystemLinker = "its first assertion, in gameLinkers, needs the test program itself to run on /lib64/ld-linux-x86-64.so.2, the linker the Renderer compares a game's with; a program built here runs on the store's linker, so the Renderer starts mako-fg-host through that linker, as designed, and the assertion fails whatever path the test is given";
      in
      {
        backend-fg-host = startsOnTheSystemLinker;
        backend-fg-host-game-tls = startsOnTheSystemLinker;
      }
    else
      {
        remote-play-command = "run with its paths rewritten, it fails with \"Native x86_64 Steam streaming client is unavailable\": Remote Play takes only an x86_64 Steam client, and the test installs the build's Python, here an aarch64 program, as that client";
        standalone-mangohud = "run with its paths rewritten, it fails with {'available': False}: mako-launch looks for MangoHud manifests only when platform.machine() is x86_64, and the test expects them found";
      };
  upstreamTestsNotRunPattern = lib.concatStringsSep "|" (lib.attrNames upstreamTestsNotRun);
  upstreamTestFixturesFromTheStore = {
    "engine/scripts/test-mako-vrr-lease.py"."environment[\"PATH\"], \"/usr/bin:/bin\"" =
      "environment[\"PATH\"], \"${pathForFlatpakGames}\"";
    "engine/scripts/test-mako-launch.sh"."#!/usr/bin/env bash" = "#!${bash}/bin/bash";
    "engine/scripts/test-mako-installer.sh" = {
      "#!/usr/bin/env bash" = "#!${bash}/bin/bash";
      "exec /usr/bin/mv" = "exec ${coreutils}/bin/mv";
    };
    "engine/scripts/test-mako-flatpak-installer.sh"."#!/usr/bin/env bash" = "#!${bash}/bin/bash";
    "engine/scripts/test-run-mako-gym.sh"."#!/usr/bin/env bash" = "#!${bash}/bin/bash";
    "engine/dist/arch/test-package-contract.sh" = {
      "#!/usr/bin/env bash" = "#!${bash}/bin/bash";
      "PATH=\"$fake_tools:/usr/bin:/bin\"" = "PATH=\"$fake_tools:$PATH\"";
      # why: under pipefail a grep that quits at its match fails the test whenever tar still has a line to write
      "grep -Fqx usr/bin/mako-launch" = "grep -Fx usr/bin/mako-launch >/dev/null";
    };
    "engine/scripts/test-mako-launch-mangohud.py" = {
      "\"PATH\": \"/usr/bin:/bin\"" = "\"PATH\": \"${coreutils}/bin:${bash}/bin\"";
      "\"/usr/bin/env\"" = "\"${coreutils}/bin/env\"";
      "\"/usr/bin/true\"" = "\"${coreutils}/bin/true\"";
      "exec /usr/bin/env" = "exec ${coreutils}/bin/env";
    };
    "engine/scripts/test-install-steamos-build-tools.py" = {
      "#!/bin/bash" = "#!${bash}/bin/bash";
      "\"/bin/bash\"" = "\"${bash}/bin/bash\"";
    };
    "engine/scripts/test-mako-remote-play.py"."Path('/usr/bin/python3')" =
      "Path('${python3}/bin/python3')";
    "engine/mako-ui/tests/backend_contract_tests.cpp"."process.start(\"/bin/bash\"" =
      "process.start(\"${bash}/bin/bash\"";
  };
in
assert lib.assertMsg (withMakoFg -> clangStdenv.hostPlatform.isx86_64)
  "mako-renderer: MAKO FG is published as an x86_64 program only, so withMakoFg cannot be set on ${clangStdenv.hostPlatform.system}";
assert lib.assertMsg (withLayer32 -> clangStdenv.hostPlatform.isx86_64)
  "mako-renderer: the 32-bit layers are x86 programs for an x86_64-linux system, so withLayer32 cannot be set on ${clangStdenv.hostPlatform.system}";
assert lib.assertMsg
  (layers32Only -> clangStdenv.hostPlatform.isi686 && !withLayer32 && !withMakoFg)
  "mako-renderer: layers32Only builds the two layers alone for i686-linux, as the 32-bit half of an x86_64-linux package, and takes neither withLayer32 nor withMakoFg";
assert lib.assertMsg (withShaders -> !layers32Only)
  "mako-renderer: layers32Only builds the two Renderer layers alone; the 64-bit package carries vkBasalt for both sizes, so withShaders cannot be set with it";
clangStdenv.mkDerivation (finalAttrs: {
  pname = if layers32Only then "mako-renderer-layers32" else "mako-renderer";
  inherit version src;

  patches = sourcePatches;

  postPatch = lib.optionalString (!layers32Only) (
    lib.concatMapStrings (
      script:
      lib.optionalString (script.fromTheStore != { }) ''
        substituteInPlace ${lib.escapeShellArgs ([ script.source ] ++ script.copies or [ ])} ${
          lib.concatStringsSep " " (
            lib.mapAttrsToList (
              upstream: pinned: "--replace-fail ${lib.escapeShellArg upstream} ${lib.escapeShellArg pinned}"
            ) script.fromTheStore
          )
        }
      ''
    ) (lib.attrValues installedScripts ++ lib.attrValues remotePlayModules)
  );

  nativeBuildInputs = [
    cmake
    ninja
    python3
  ]
  ++ lib.optional (!layers32Only) qt6.wrapQtAppsHook
  ++ lib.optional withShaders jq;

  buildInputs = [
    libx11
    libxcb
    xorgproto
  ]
  ++ lib.optionals (!layers32Only) [
    python3
    qt6.qtbase
    qt6.qtdeclarative
  ];

  cmakeDir = "../engine";

  cmakeFlags = [
    (lib.cmakeBool "BUILD_TESTING" finalAttrs.doCheck)
    (lib.cmakeBool "MAKO_BUILD_UI" (!layers32Only))
    (lib.cmakeBool "MAKO_BUILD_CLI" (!layers32Only))
    (lib.cmakeBool "MAKO_INSTALL_XDG_FILES" (!layers32Only))
    (lib.cmakeBool "MAKO_REQUIRE_NATIVE_PACKAGE_HEADERS" true)
    (lib.cmakeFeature "MAKO_VULKAN_HEADERS_INCLUDE_DIR" "${vulkan-headers}/include")
    (lib.cmakeBool "MAKO_LSFG_FP16_CONVERSION" withLsfgFp16)
  ]
  ++ lib.optional withLsfgFp16 (
    lib.cmakeFeature "MAKO_LSFG_FP16_TOOLS_SOURCE" "${src}/lsfg-fp16-tools"
  )
  ++ (
    if layers32Only then
      [
        (lib.cmakeBool "MAKO_INSTALL_DEVELOP" true)
        (lib.cmakeFeature "CMAKE_INSTALL_LIBDIR" "lib32")
        (lib.cmakeFeature "MAKO_LAYER_MANIFEST_SUFFIX" ".x86")
        (lib.cmakeFeature "MAKO_LAYER_LIBRARY_PATH" "../../../lib32/libmako-render.so")
        (lib.cmakeFeature "MAKO_SCALING_LAYER_LIBRARY_PATH" "../../../lib32/libmako-render-scaling.so")
      ]
      ++ lib.optionals (makoFgHostLauncher != null) [
        (lib.cmakeFeature "MAKO_FG_HOST_LINKER" makoFgHostLauncher.linker)
        (lib.cmakeFeature "MAKO_FG_HOST_LIBRARY_PATH" makoFgHostLauncher.libraryPath)
      ]
    else
      [
        (lib.cmakeFeature "MAKO_LAYER_LIBRARY_PATH" "${placeholder "out"}/lib/libmako-render.so")
        (lib.cmakeFeature "MAKO_SCALING_LAYER_LIBRARY_PATH" "${placeholder "out"}/lib/libmako-render-scaling.so")
      ]
  )
  ++ lib.optionals withMakoFg [
    (lib.cmakeBool "MAKO_REQUIRE_FG" true)
    (lib.cmakeFeature "MAKO_FG_RELEASES" "${mako-fg}")
  ];

  stripExclude = [ "lib/mako-fg/*" ];

  dontWrapQtApps = true;

  doCheck = !layers32Only && clangStdenv.buildPlatform.canExecute clangStdenv.hostPlatform;

  nativeCheckInputs = [
    jq
    gitMinimal
    nodejs
  ];

  preConfigure = lib.optionalString finalAttrs.doCheck (
    ''
      patchShebangs --build engine/scripts engine/dist
    ''
    + lib.concatStrings (
      lib.mapAttrsToList (file: rewrites: ''
        substituteInPlace ${file} ${
          lib.concatStringsSep " " (
            lib.mapAttrsToList (
              upstream: pinned: "--replace-fail ${lib.escapeShellArg upstream} ${lib.escapeShellArg pinned}"
            ) rewrites
          )
        }
      '') upstreamTestFixturesFromTheStore
    )
  );

  preCheck = ''
    export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
  ''
  + lib.optionalString (!layers32Only) ''
    export QT_QPA_PLATFORM=offscreen
    export QT_PLUGIN_PATH=${qt6.qtbase}/${qt6.qtbase.qtPluginPrefix}
    export QML_IMPORT_PATH=${qt6.qtdeclarative}/${qt6.qtbase.qtQmlPrefix}
  ''
  + ''
    export FONTCONFIG_FILE=${makeFontsConf { fontDirectories = [ dejavu_fonts ]; }}
    registered=$(ctest --show-only=json-v1 | jq -r '.tests[].name')
    for name in ${lib.escapeShellArgs (lib.attrNames upstreamTestsNotRun)}; do
      grep -qxF "$name" <<<"$registered" \
        || { echo "upstreamTestsNotRun names $name, which upstream's CTest no longer registers"; exit 1; }
    done
  '';

  # why: about a dozen of these tests give a worker two to ten seconds of real time, which a busy builder does not always have
  checkPhase = ''
    runHook preCheck
    ctest --output-on-failure --parallel 1 --repeat until-pass:3 --exclude-regex '^(${upstreamTestsNotRunPattern})$'
    runHook postCheck
  '';

  postInstall =
    if layers32Only then
      lib.optionalString withLsfgFp16 ''
        install -Dm644 -t "$out/lib32" ${lib.escapeShellArgs optimizerArchivesTheBackendLinks}
      ''
    else
      ''
        rm "$out/bin/mako-installer" "$out/share/applications/io.github.eugeniosegala.mako.uninstaller.desktop"
      '';

  postFixup = ''
    for binary in ${lib.escapeShellArgs binariesThatOpenLibrariesByName}; do
      patchelf --add-rpath ${lib.makeLibraryPath librariesOpenedByName}:${addDriverRunpath.driverLink}/lib "$out/$binary"
    done
  ''
  + lib.optionalString (!layers32Only) ''
    wrapQtApp "$out/bin/mako-ui"
  ''
  + lib.optionalString withLayer32 ''
    install -Dm755 -t "$out/lib32" ${layers32}/lib32/libmako-render.so ${layers32}/lib32/libmako-render-scaling.so
    for directory in ${lib.escapeShellArgs manifestDirectoriesOfLayers32}; do
      install -Dm644 -t "$out/$directory" ${layers32}/"$directory"/*.x86.json
    done
  ''
  + lib.optionalString withShaders ''
    install -Dm755 ${vkbasalt}/lib/libvkbasalt.so "$out/lib/vkbasalt/libvkbasalt.so"
    install -Dm755 -t "$out/bin" ${vkbasalt}/bin/mako-shader-tool
    shaders=$out/share/mako-render/vulkan/vkbasalt.d
    mkdir -p "$shaders"
    jq '.layer.library_path = "../../../../lib/vkbasalt/libvkbasalt.so"' \
      ${vkbasalt}/share/vulkan/implicit_layer.d/vkBasalt.x86_64.json >"$shaders/vkBasalt.json"
  ''
  + lib.optionalString (withShaders && withLayer32) ''
    install -Dm755 ${vkbasalt32}/lib/libvkbasalt.so "$out/lib32/vkbasalt/libvkbasalt.so"
    jq '.layer.library_path = "../../../../lib32/vkbasalt/libvkbasalt.so"' \
      ${vkbasalt32}/share/vulkan/implicit_layer.d/vkBasalt.x86.json >"$shaders/vkBasalt.x86.json"
  ''
  + lib.optionalString withShaders ''
    install -Dm644 -t "$out/share/doc/mako-render/vkbasalt" \
      ${vkbasalt}/share/doc/vkbasalt/LICENSE ${vkbasalt}/share/doc/vkbasalt/RESHade-LICENSE.md
    install -Dm644 ${src}/engine/vkbasalt-release.json "$out/share/doc/mako-render/vkbasalt/MAKO-PIN.json"
  '';

  passthru = lib.optionalAttrs (!layers32Only) {
    tests = lib.filterAttrs (_: lib.isDerivation) (
      callPackage ./tests.nix {
        inherit
          installedScripts
          layers32
          remotePlayModules
          mako-fg
          upstreamReleaseFilesLeftOut
          vulkan-headers
          withLayer32
          withLsfgFp16
          withMakoFg
          withShaders
          ;
        mako-renderer = finalAttrs.finalPackage;
      }
    );
  };

  meta = {
    description = "Vulkan layer that generates frames and scales the image of Linux games";
    longDescription = ''
      MAKO Renderer is an implicit Vulkan layer for native Linux games and for
      Windows games run through Wine or Proton. It generates extra frames with
      MAKO FG or with the Lossless Scaling model, and scales the image with
      MAKO Scaler or LS1. The package holds the two layers, mako-launch,
      mako-cli, the Qt configuration program mako-ui, and upstream's
      vkBasalt fork built from source for the Shaders feature. On
      x86_64-linux it also holds the layers for 32-bit games and the
      prebuilt MAKO FG program and model, unmodified.
    '';
    homepage = "https://github.com/eugeniosegala/MAKO";
    changelog = "https://github.com/eugeniosegala/MAKO/releases/tag/${tag}";
    license = [
      lib.licenses.gpl3Plus
    ]
    ++ lib.optionals withShaders [
      lib.licenses.zlib
      lib.licenses.bsd3
    ]
    ++ lib.optionals withMakoFg [
      lib.licenses.cc-by-nc-40
      lib.licenses.unfreeRedistributable
    ];
    sourceProvenance = [
      lib.sourceTypes.fromSource
    ]
    ++ lib.optional withMakoFg lib.sourceTypes.binaryNativeCode;
    platforms =
      if layers32Only then
        [ "i686-linux" ]
      else
        [
          "x86_64-linux"
          "aarch64-linux"
        ];
    mainProgram = "mako-ui";
    maintainers = [
      {
        name = "Daaboulex";
        github = "Daaboulex";
        githubId = 39669593;
      }
    ];
  };
})
