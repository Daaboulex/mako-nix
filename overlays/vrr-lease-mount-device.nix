{
  meta = {
    reason = "mako-vrr-lease looks a lock's holder up in /proc/locks by the device stat reports, which on a btrfs subvolume is the subvolume's own while /proc/locks names the filesystem's, so the lease never finds the game there; the patch takes the device from the lock file's mount, as /proc/locks does";
    upstream = "https://github.com/eugeniosegala/MAKO/issues/137";
    owns = [ "overlays/vrr-lease-mount-device.patch" ];
  };
  dropWhenBuilds =
    pkgs:
    (builtins.getFlake (toString ../.)).inputs.std.lib.sourceContainsPatch {
      inherit pkgs;
      inherit (pkgs.mako-renderer) src;
      patch = ./vrr-lease-mount-device.patch;
    };
  overlay = _final: prev: {
    mako-renderer = prev.mako-renderer.override (previous: {
      sourcePatches = previous.sourcePatches or [ ] ++ [ ./vrr-lease-mount-device.patch ];
    });
  };
}
