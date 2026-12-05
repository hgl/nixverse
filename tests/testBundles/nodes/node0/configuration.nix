{
  lib,
  inputs',
  modules',
  pkgs',
  services',
  ...
}:
let
  str = lib.mkOption {
    type = lib.types.str;
  };
in
{
  imports = [
    modules'.rootModule
    modules'.bundleModule
    modules'.publicOnlyModule
    modules'.privateModule
    modules'.folderOnlyModule
    modules'.folderOsModule
    modules'.folderOverrideModule
    services'.pair.config.roles.server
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
    hasBundleInput = lib.mkOption {
      type = lib.types.bool;
    };
  };

  config = {
    rootPkg = pkgs'.rootPkg;
    bundlePkg = pkgs'.pkg;
    publicOnlyPkg = pkgs'.publicOnlyPkg;
    extraPkg = pkgs'.extra;
    folderOnlyPkg = pkgs'.folderOnlyPkg;
    usesOthersPkg = pkgs'.usesOthers;
    hasBundleInput = inputs' ? sample || inputs' ? folderOnly;
  };
}
