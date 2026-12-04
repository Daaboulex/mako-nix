{
  meta = {
    reason = "upstream's 32-bit layer starts the 64-bit mako-fg-host directly, which needs /lib64/ld-linux-x86-64.so.2; the patch adds a MAKO_FG_HOST_LINKER option, set by the package to the store's 64-bit dynamic linker, that the layer starts it through when that file exists";
    added = "2026-12-04";
    owns = [ "overlays/mako-fg-host-linker.patch" ];
  };
  dropWhenBuilds =
    pkgs:
    (builtins.getFlake (toString ../.)).inputs.std.lib.sourceContainsPatch {
      inherit pkgs;
      inherit (pkgs.mako-renderer) src;
      patch = ./mako-fg-host-linker.patch;
    };
  overlay = _final: prev: {
    mako-renderer = prev.mako-renderer.override (previous: {
      sourcePatches = previous.sourcePatches or [ ] ++ [ ./mako-fg-host-linker.patch ];
    });
  };
}
