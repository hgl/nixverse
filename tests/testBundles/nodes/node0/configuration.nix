{
  lib,
  my,
  ...
}:
let
  str = lib.mkOption {
    type = lib.types.str;
  };
in
{
  imports = [
    my.modules.rootModule
    my.modules.bundleModule
    my.modules.publicOnlyModule
    my.modules.privateModule
    my.modules.folderOnlyModule
    my.modules.folderOsModule
    my.modules.folderOverrideModule
    my.services.pair.config.roles.server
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
    rootPkg = my.pkgs.rootPkg;
    bundlePkg = my.pkgs.pkg;
    publicOnlyPkg = my.pkgs.publicOnlyPkg;
    extraPkg = my.pkgs.extra;
    folderOnlyPkg = my.pkgs.folderOnlyPkg;
    usesOthersPkg = my.pkgs.usesOthers;
    hasBundleInput = my.inputs' ? sample || my.inputs' ? folderOnly;
  };
}
