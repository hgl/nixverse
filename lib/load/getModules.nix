# The modules of a type (`nixos`, `darwin` or `home`) in `<dir>/<type>/<name>`
# of the directories, ready to be imported. Modules under `<dir>/os` are
# available to both `nixos` and `darwin`.
{
  lib,
  lib',
  userFlakePath,
}:
let
  # The files of each module of a type in the directories, by module name. A
  # module that exists in several directories, like a public and a private one,
  # is made of all of them.
  getModulePaths =
    dirs: moduleType:
    let
      typePaths = lib'.genImportPathAttrs (map (dir: "${dir}/${moduleType}") dirs);
      osPaths = lib.optionalAttrs (lib.elem moduleType [
        "nixos"
        "darwin"
      ]) (lib'.genImportPathAttrs (map (dir: "${dir}/os") dirs));
      moduleNameCollisions = lib.intersectAttrs osPaths typePaths;
      moduleNameCollision = lib.head (lib.attrNames moduleNameCollisions);
      relative = paths: lib.removePrefix "${userFlakePath}/" (lib.head paths);
    in
    assert lib.assertMsg (moduleNameCollisions == { })
      "Module `${moduleNameCollision}` exists in both `${relative osPaths.${moduleNameCollision}}` and `${relative typePaths.${moduleNameCollision}}`";
    osPaths // typePaths;
in
dirs: moduleType:
lib.mapAttrs (name: paths: {
  imports = paths;
}) (getModulePaths dirs moduleType)
