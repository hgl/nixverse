{
  lib,
  lib',
  userFlake,
  ...
}:
let
  userFlakePath = userFlake.outPath;
  userModules = import ../../lib/load/userModules.nix {
    inherit lib userFlakePath;
    genUserPathAttrs = import ../../lib/load/genUserPathAttrs.nix {
      inherit lib lib' userFlakePath;
      userBundleNames = [ ];
    };
  };
  evalModule = module: (lib.evalModules { modules = [ module ]; }).config.test;
in
{
  osModules = {
    expr = {
      nixosOsOnly = (evalModule userModules.nixos.osOnly).osOnly;
      darwinOsOnly = (evalModule userModules.darwin.osOnly).osOnly;
      nixosOverridden = (evalModule userModules.nixos.overridden).overridden;
      darwinOverridden = (evalModule userModules.darwin.overridden).overridden;
    };
    expected = {
      nixosOsOnly = "os";
      darwinOsOnly = "os";
      nixosOverridden = "nixos";
      darwinOverridden = "darwin";
    };
  };
}
