{
  meta = {
    reason = "upstream's menu entry waits for a window named io.github.eugeniosegala.mako and mako-ui never sets that name, so a desktop shows the window without its icon and apart from its launcher; the patch sets it";
    owns = [ "overlays/window-name.patch" ];
  };
  dropWhenBuilds =
    pkgs:
    (builtins.getFlake "git+file://${toString ../.}?shallow=1").inputs.std.lib.sourceContainsPatch {
      inherit pkgs;
      inherit (pkgs.mako-renderer) src;
      patch = ./window-name.patch;
    };
  overlay = _final: prev: {
    mako-renderer = prev.mako-renderer.override (previous: {
      sourcePatches = previous.sourcePatches or [ ] ++ [ ./window-name.patch ];
    });
  };
}
