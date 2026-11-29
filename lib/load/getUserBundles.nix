# Each bundle's modules and roles of a type, which configurations get in
# `bundles'`, besides the bundle's packages from getUserBundlePkgs.
#
#   bundles/<bundle>/modules/<type>/<name>   bundles'.<bundle>.modules.<name>
#   bundles/<bundle>/roles/<role>/<type>     bundles'.<bundle>.roles.<role>
#
# A role is a module for one part of what the bundle sets up, meant for the
# nodes playing that part.
{
  lib,
  lib',
  userFlakePath,
  userBundleNames,
  getModules,
}:
let
  bundleDirs = bundleName: [
    "${userFlakePath}/bundles/${bundleName}"
    "${userFlakePath}/private/bundles/${bundleName}"
  ];
  getRoleNames =
    bundleName:
    lib.unique (
      lib.concatMap (
        dir:
        lib.optionals (lib.pathExists "${dir}/roles") (
          lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir "${dir}/roles"))
        )
      ) (bundleDirs bundleName)
    );
  # The files of a role written for exactly this type. A role that exists in
  # both the public and the private bundle is made of both.
  getRoleTypePaths =
    bundleName: roleName: type:
    lib.concatMap (dir: lib'.optionalImportPath "${dir}/roles/${roleName}" type) (
      bundleDirs bundleName
    );
  # The files of a role a configuration of this type imports, where `os` ones
  # serve both `nixos` and `darwin`.
  getRolePaths =
    bundleName: roleName: moduleType:
    let
      typePaths = getRoleTypePaths bundleName roleName moduleType;
      osPaths = lib.optionals (lib.elem moduleType [
        "nixos"
        "darwin"
      ]) (getRoleTypePaths bundleName roleName "os");
      relative =
        path:
        lib.removePrefix "${userFlakePath}/" (
          lib.removeSuffix "/default.nix" (lib.removeSuffix ".nix" path)
        );
    in
    assert lib.assertMsg (typePaths == [ ] || osPaths == [ ])
      "Role `${roleName}` exists in both `${relative (lib.head osPaths)}` and `${relative (lib.head typePaths)}`";
    osPaths ++ typePaths;
  getRoles =
    bundleName: moduleType:
    lib.concatMapAttrs (
      roleName: _:
      let
        paths = getRolePaths bundleName roleName moduleType;
      in
      lib.optionalAttrs (paths != [ ]) {
        ${roleName} = {
          imports = paths;
        };
      }
    ) (lib.genAttrs (getRoleNames bundleName) (_: null));

in
# The type of modules to offer: `nixos`, `darwin` or `home`.
moduleType:
lib.genAttrs userBundleNames (bundleName: {
  modules = getModules (map (dir: "${dir}/modules") (bundleDirs bundleName)) moduleType;
  roles = getRoles bundleName moduleType;
})
