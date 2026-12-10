{
  meta = {
    reason = "upstream's DLL inspection test rewrites a DLL at the same size, restores its mtime and expects the archive cache to see the change through ctime; on a filesystem without fine-grained timestamps the rewrite lands in the same ctime tick as the first write and the test fails, though the cache works as designed; the patch waits until the file's ctime moves before each rewrite";
    upstream = "https://github.com/eugeniosegala/MAKO/issues/142";
    owns = [ "overlays/dll-inspection-change-time.patch" ];
  };
  dropWhenBuilds =
    pkgs:
    (builtins.getFlake (toString ../.)).inputs.std.lib.sourceContainsPatch {
      inherit pkgs;
      inherit (pkgs.mako-renderer) src;
      patch = ./dll-inspection-change-time.patch;
    };
  overlay = _final: prev: {
    mako-renderer = prev.mako-renderer.override (previous: {
      sourcePatches = previous.sourcePatches or [ ] ++ [ ./dll-inspection-change-time.patch ];
    });
  };
}
