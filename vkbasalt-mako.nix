{
  lib,
  stdenv,
  glslang,
  libx11,
  meson,
  ninja,
  pkg-config,
  python3,
  makoSource,
  makoVersion,
  vulkan-headers,
}:
let
  manifest = if stdenv.hostPlatform.is64bit then "vkBasalt.x86_64.json" else "vkBasalt.x86.json";
in
stdenv.mkDerivation {
  pname = "vkbasalt-mako-renderer";
  version = makoVersion;

  src = "${makoSource}/vkbasalt";

  nativeBuildInputs = [
    glslang
    meson
    ninja
    pkg-config
    python3
  ];

  buildInputs = [ libx11 ];

  mesonBuildType = "release";

  mesonFlags = [
    (lib.mesonBool "with_json" false)
    (lib.mesonOption "vulkan_headers" "${vulkan-headers}/include")
  ];

  doCheck = true;

  preCheck = ''
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
  '';

  postInstall = ''
    install -Dm644 packaging/${manifest} "$out/share/vulkan/implicit_layer.d/${manifest}"
    install -Dm644 ${makoSource}/vkbasalt/LICENSE "$out/share/doc/vkbasalt/LICENSE"
    install -Dm644 ${makoSource}/vkbasalt/src/reshade/LICENSE.md "$out/share/doc/vkbasalt/RESHade-LICENSE.md"
  '';

  meta = {
    description = "MAKO Renderer's fork of the vkBasalt post-processing layer, at the commit a MAKO Renderer release pins";
    homepage = "https://github.com/eugeniosegala/vkBasalt";
    license = [
      lib.licenses.zlib
      lib.licenses.bsd3
    ];
    platforms = [
      "x86_64-linux"
      "i686-linux"
      "aarch64-linux"
    ];
    maintainers = [
      {
        name = "Daaboulex";
        github = "Daaboulex";
        githubId = 39669593;
      }
    ];
  };
}
