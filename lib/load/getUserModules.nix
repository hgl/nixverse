# The modules of a type (`nixos`, `darwin` or `home`) in `modules`
# directories, the flake's and the bundles', by name (see genUserPathAttrs),
# ready to be imported:
#
#   modules/<type>/<name>   my.modules.<name>
#
# Modules in `modules/os` are available to both `nixos` and `darwin`. A module
# in both the flake and its private directory is made of both.
{
  lib,
  userFlakePath,
  genUserPathAttrs,
}:
moduleType:
let
  typePaths = genUserPathAttrs "modules/${moduleType}";
  osPaths = lib.optionalAttrs (lib.elem moduleType [
    "nixos"
    "darwin"
  ]) (genUserPathAttrs "modules/os");
  collisions = lib.intersectAttrs osPaths typePaths;
  collision = lib.head (lib.attrNames collisions);
  relative = paths: lib.removePrefix "${userFlakePath}/" (lib.head paths);
in
assert lib.assertMsg (collisions == { })
  "Module `${collision}` exists in both `${relative osPaths.${collision}}` and `${
    relative typePaths.${collision}
  }`";
lib.mapAttrs (name: paths: { imports = paths; }) (osPaths // typePaths)
