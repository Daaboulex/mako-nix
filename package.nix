{
  lib,
  addDriverRunpath,
  callPackage,
  clangStdenv,
  cmake,
  coreutils,
  dejavu_fonts,
  fetchFromGitHub,
  gawk,
  gnugrep,
  gnused,
  jq,
  libx11,
  libxcb,
  makeFontsConf,
  ninja,
  python3,
  qt6,
  vkd3d,
  vulkan-headers,
  vulkan-loader,
  wayland,
  xorgproto,
  mako-fg ? callPackage ./mako-fg.nix { },
  withMakoFg ? clangStdenv.hostPlatform.isx86_64,
}:
let
  tag = "render-v5.5.0";
  librariesOpenedByName = [
    libx11
    libxcb
    vkd3d
    vulkan-loader
    wayland
  ];
  binariesThatOpenLibrariesByName = [
    "lib/libmako-render.so"
    "lib/libmako-render-scaling.so"
    "bin/mako-cli"
    "bin/mako-ui"
  ];
  installedScripts = {
    mako-diagnostics = {
      source = "scripts/mako-diagnostics";
      commandsFromTheStore = {
        "cat <<'EOF'" = "${coreutils}/bin/cat <<'EOF'";
        "awk -v renderer=" = "${gawk}/bin/awk -v renderer=";
        "grep -a" = "${gnugrep}/bin/grep -a";
        "tail -n " = "${coreutils}/bin/tail -n ";
        "| sed -n " = "| ${gnused}/bin/sed -n ";
      };
    };
    mako-launch = {
      source = "engine/scripts/mako-launch";
      commandsFromTheStore = {
        "python3 - \"$1\"" = "${python3.interpreter} - \"$1\"";
        "cat <<'EOF'" = "${coreutils}/bin/cat <<'EOF'";
        "dirname -- " = "${coreutils}/bin/dirname -- ";
        "stat -Lc " = "${coreutils}/bin/stat -Lc ";
        "LC_ALL=C awk '" = "LC_ALL=C ${gawk}/bin/awk '";
      };
    };
    mako-remote-play = {
      source = "engine/scripts/mako-remote-play";
      commandsFromTheStore = { };
    };
    mako-vrr-lease = {
      source = "engine/scripts/mako-vrr-lease";
      commandsFromTheStore = { };
    };
  };
  upstreamReleaseFilesLeftOut = {
    "bin/mako-installer" = "mako-installer installs into and removes from the home directory";
    "share/applications/io.github.eugeniosegala.mako.uninstaller.desktop" =
      "its entry starts mako-installer --uninstall";
    "lib32/*" = "the package builds no 32-bit layer";
    "*.x86.json" = "the package builds no 32-bit layer";
    "*/vkbasalt/*" = "the package carries no build of upstream's vkBasalt";
    "*/vkbasalt.d/*" = "the package carries no build of upstream's vkBasalt";
  }
  // lib.optionalAttrs (!withMakoFg) {
    "lib/mako-fg/*" = "MAKO FG is left out";
    "share/doc/mako-render/mako-fg/*" = "MAKO FG is left out";
  }
  // lib.optionalAttrs (!clangStdenv.hostPlatform.isx86_64) {
    "share/mako-render/mako_remote_play/libmako-remote-play-sdr.so" =
      "upstream builds the native Remote Play helper for x86_64 only";
  };
  upstreamTestsThatCannotRunInTheSandbox =
    let
      writesEnvScripts = "it writes and runs scripts that start with #!/usr/bin/env, which the build sandbox does not have";
    in
    {
      arch-package-contract = writesEnvScripts;
      mako-gym-bridge-contract = writesEnvScripts;
      remote-play-command = "it runs /usr/bin/python3, which the build sandbox does not have";
      standalone-flatpak-installer = writesEnvScripts;
      standalone-installer = writesEnvScripts;
      standalone-launcher = writesEnvScripts;
      standalone-mangohud = "it starts /usr/bin/env and /usr/bin/true through mako-launch, which the build sandbox does not have";
      steamos-build-tools = "it runs /bin/bash, which the build sandbox does not have";
      ui-backend-contract = "it runs /bin/bash with PATH=/usr/bin:/bin, which the build sandbox does not have";
    }
    // lib.optionalAttrs clangStdenv.hostPlatform.isx86_64 {
      backend-fg-host = "on x86_64 it copies /lib64/ld-linux-x86-64.so.2, which the build sandbox does not have";
      backend-fg-host-game-tls = "on x86_64 it copies /lib64/ld-linux-x86-64.so.2, which the build sandbox does not have";
    };
  upstreamTestsLeftOut = lib.concatStringsSep "|" (
    lib.attrNames upstreamTestsThatCannotRunInTheSandbox
  );
in
assert lib.assertMsg (withMakoFg -> clangStdenv.hostPlatform.isx86_64)
  "mako-renderer: MAKO FG is published as an x86_64 program only, so withMakoFg cannot be set on ${clangStdenv.hostPlatform.system}";
clangStdenv.mkDerivation (finalAttrs: {
  pname = "mako-renderer";
  version = lib.removePrefix "render-v" tag;

  src = fetchFromGitHub {
    owner = "eugeniosegala";
    repo = "MAKO";
    inherit tag;
    hash = "sha256-dMQBmCTVayNeq3ecXwtkKJb53Ns9ps8GLbFy+gOJnUI=";
  };

  postPatch = lib.concatMapStrings (
    script:
    lib.optionalString (script.commandsFromTheStore != { }) ''
      substituteInPlace ${script.source} ${
        lib.concatStringsSep " " (
          lib.mapAttrsToList (
            upstream: pinned: "--replace-fail ${lib.escapeShellArg upstream} ${lib.escapeShellArg pinned}"
          ) script.commandsFromTheStore
        )
      }
    ''
  ) (lib.attrValues installedScripts);

  nativeBuildInputs = [
    cmake
    ninja
    qt6.wrapQtAppsHook
  ];

  buildInputs = [
    libx11
    libxcb
    python3
    qt6.qtbase
    qt6.qtdeclarative
    xorgproto
  ];

  cmakeDir = "../engine";

  cmakeFlags = [
    (lib.cmakeBool "BUILD_TESTING" finalAttrs.doCheck)
    (lib.cmakeBool "MAKO_BUILD_UI" true)
    (lib.cmakeBool "MAKO_INSTALL_XDG_FILES" true)
    (lib.cmakeBool "MAKO_REQUIRE_NATIVE_PACKAGE_HEADERS" true)
    (lib.cmakeFeature "MAKO_VULKAN_HEADERS_INCLUDE_DIR" "${vulkan-headers}/include")
    (lib.cmakeFeature "MAKO_LAYER_LIBRARY_PATH" "${placeholder "out"}/lib/libmako-render.so")
    (lib.cmakeFeature "MAKO_SCALING_LAYER_LIBRARY_PATH" "${placeholder "out"}/lib/libmako-render-scaling.so")
  ]
  ++ lib.optionals withMakoFg [
    (lib.cmakeBool "MAKO_REQUIRE_FG" true)
    (lib.cmakeFeature "MAKO_FG_RELEASES" "${mako-fg}")
  ];

  stripExclude = [ "lib/mako-fg/*" ];

  dontWrapQtApps = true;

  doCheck = clangStdenv.buildPlatform.canExecute clangStdenv.hostPlatform;

  nativeCheckInputs = [ jq ];

  preCheck = ''
    export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    export QT_QPA_PLATFORM=offscreen
    export QT_PLUGIN_PATH=${qt6.qtbase}/${qt6.qtbase.qtPluginPrefix}
    export QML_IMPORT_PATH=${qt6.qtdeclarative}/${qt6.qtbase.qtQmlPrefix}
    export FONTCONFIG_FILE=${makeFontsConf { fontDirectories = [ dejavu_fonts ]; }}
    registered=$(ctest --show-only=json-v1 | jq -r '.tests[].name')
    for name in ${lib.escapeShellArgs (lib.attrNames upstreamTestsThatCannotRunInTheSandbox)}; do
      grep -qxF "$name" <<<"$registered" \
        || { echo "upstreamTestsThatCannotRunInTheSandbox names $name, which upstream's CTest no longer registers"; exit 1; }
    done
  '';

  checkPhase = ''
    runHook preCheck
    ctest --output-on-failure --parallel 1 --exclude-regex '^(${upstreamTestsLeftOut})$'
    runHook postCheck
  '';

  postInstall = ''
    rm "$out/bin/mako-installer" "$out/share/applications/io.github.eugeniosegala.mako.uninstaller.desktop"
  '';

  postFixup = ''
    for binary in ${lib.escapeShellArgs binariesThatOpenLibrariesByName}; do
      patchelf --add-rpath ${lib.makeLibraryPath librariesOpenedByName}:${addDriverRunpath.driverLink}/lib "$out/$binary"
    done
    wrapQtApp "$out/bin/mako-ui"
  '';

  passthru.tests = lib.filterAttrs (_: lib.isDerivation) (
    callPackage ./tests.nix {
      inherit
        installedScripts
        mako-fg
        upstreamReleaseFilesLeftOut
        withMakoFg
        ;
      mako-renderer = finalAttrs.finalPackage;
    }
  );

  meta = {
    description = "Vulkan layer that generates frames and scales the image of Linux games";
    longDescription = ''
      MAKO Renderer is an implicit Vulkan layer for native Linux games and for
      Windows games run through Wine or Proton. It generates extra frames with
      MAKO FG or with the Lossless Scaling model, and scales the image with
      MAKO Scaler or LS1. The package holds the two layers, mako-launch,
      mako-cli and the Qt configuration program mako-ui. On x86_64-linux it
      also holds the prebuilt MAKO FG program and model, unmodified.
    '';
    homepage = "https://github.com/eugeniosegala/MAKO";
    changelog = "https://github.com/eugeniosegala/MAKO/releases/tag/${tag}";
    license = [
      lib.licenses.gpl3Plus
    ]
    ++ lib.optionals withMakoFg [
      lib.licenses.cc-by-nc-40
      lib.licenses.unfreeRedistributable
    ];
    sourceProvenance = [
      lib.sourceTypes.fromSource
    ]
    ++ lib.optional withMakoFg lib.sourceTypes.binaryNativeCode;
    platforms = [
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
