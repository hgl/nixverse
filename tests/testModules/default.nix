{
  lib,
  lib',
  userFlake,
  ...
}:
let
  getModules = import ../../lib/load/getModules.nix {
    inherit lib lib';
    userFlakePath = userFlake.outPath;
  };
  getUserModules = getModules [
    "${userFlake.outPath}/modules"
    "${userFlake.outPath}/private/modules"
  ];
  evalModule = module: (lib.evalModules { modules = [ module ]; }).config.test;
in
{
  osModules = {
    expr = {
      nixosOsOnly = (evalModule (getUserModules "nixos").osOnly).osOnly;
      darwinOsOnly = (evalModule (getUserModules "darwin").osOnly).osOnly;
      nixosOverridden = (evalModule (getUserModules "nixos").overridden).overridden;
      darwinOverridden = (evalModule (getUserModules "darwin").overridden).overridden;
    };
    expected = {
      nixosOsOnly = "os";
      darwinOsOnly = "os";
      nixosOverridden = "nixos";
      darwinOverridden = "darwin";
    };
  };
}
