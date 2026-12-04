{
  meta = {
    reason = "upstream's mako-launch turns Shaders on only when a 64-bit and a 32-bit vkBasalt are both installed, so an installation without 32-bit layers, such as aarch64-linux, could never use them; the patch requires the 32-bit pair only where a 32-bit Renderer layer or part of a 32-bit vkBasalt is installed";
    added = "2026-12-04";
    owns = [ "overlays/vkbasalt-without-32-bit-layer.patch" ];
  };
  dropWhenBuilds =
    pkgs:
    (builtins.getFlake (toString ../.)).inputs.std.lib.sourceContainsPatch {
      inherit pkgs;
      inherit (pkgs.mako-renderer) src;
      patch = ./vkbasalt-without-32-bit-layer.patch;
    };
  overlay = _final: prev: {
    mako-renderer = prev.mako-renderer.override (previous: {
      sourcePatches = previous.sourcePatches or [ ] ++ [ ./vkbasalt-without-32-bit-layer.patch ];
    });
  };
}
