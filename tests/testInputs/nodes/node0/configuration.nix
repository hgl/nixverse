{
  lib,
  my,
  ...
}:
{
  imports = [
    my.inputs'.sample.modules.flakeOnlyModule
  ];

  options.pkg = lib.mkOption {
    type = lib.types.str;
  };
  options.flakeOnlyPkg = lib.mkOption {
    type = lib.types.str;
  };
  options.legacyPkg = lib.mkOption {
    type = lib.types.str;
  };
  options.hasPublicOnlyLegacyPkg = lib.mkOption {
    type = lib.types.bool;
  };
  options.hasExtraLegacyPkg = lib.mkOption {
    type = lib.types.bool;
  };
  options.flakeOnlyModuleValue = lib.mkOption {
    type = lib.types.str;
  };

  config.pkg = my.inputs'.sample.packages.pkg;
  config.flakeOnlyPkg = my.inputs'.sample.packages.flakeOnlyPkg;
  config.legacyPkg = my.inputs'.sample.legacyPackages.legacyPkg;
  config.hasPublicOnlyLegacyPkg = my.inputs'.sample.legacyPackages ? publicOnlyLegacyPkg;
  config.hasExtraLegacyPkg = my.inputs'.sample.legacyPackages ? extraLegacyPkg;
}
