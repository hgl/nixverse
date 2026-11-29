{
  lib,
  inputs',
  modules',
  pkgs',
  bundles',
  ...
}:
let
  str = lib.mkOption {
    type = lib.types.str;
  };
in
{
  imports = [
    modules'.bundleModule
    bundles'.sample.modules.bundleModule
    bundles'.sample.modules.publicOnlyModule
    bundles'.sample.modules.privateModule
    bundles'.folderOnly.modules.folderOnlyModule
    bundles'.folderOnly.modules.folderOsModule
    bundles'.folderOnly.modules.folderOverrideModule
    bundles'.sample.roles.server
  ];

  options = {
    rootPkg = str;
    bundlePkg = str;
    publicOnlyPkg = str;
    extraPkg = str;
    folderOnlyPkg = str;
    usesOthersPkg = str;
    rootModuleValue = str;
    bundleModuleValue = str;
    publicOnlyModuleValue = str;
    privateModuleValue = str;
    folderOnlyModuleValue = str;
    folderOsModuleValue = str;
    folderOverrideModuleValue = str;
    serverRoleValue = str;
    hasBundleInput = lib.mkOption {
      type = lib.types.bool;
    };
    bundlesInRootArgs = lib.mkOption {
      type = lib.types.bool;
    };
    roleNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
    };
  };

  config = {
    rootPkg = pkgs'.pkg;
    bundlePkg = bundles'.sample.pkgs.pkg;
    publicOnlyPkg = bundles'.sample.pkgs.publicOnlyPkg;
    extraPkg = bundles'.sample.pkgs.extra;
    folderOnlyPkg = bundles'.folderOnly.pkgs.folderOnlyPkg;
    usesOthersPkg = bundles'.sample.pkgs.usesOthers;
    hasBundleInput = inputs' ? sample || inputs' ? folderOnly;
    # A bundle's packages and modules are only reachable through the bundle.
    bundlesInRootArgs = pkgs' ? extra || modules' ? publicOnlyModule;
    roleNames = lib.attrNames bundles'.sample.roles;
  };
}
