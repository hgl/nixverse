{
  lib,
  lib',
  inputs,
  userFlakePath,
}:
let
  userLibArgs = {
    inherit (inputs.nixpkgs-unstable) lib;
    my = {
      lib = userLib;
      inherit inputs;
    };
  };
  userLib =
    builtins.foldl' (acc: path: lib.recursiveUpdate acc (lib.toFunction (import path) userLibArgs)) { }
      (lib'.genImportPathAttrsByNames
        [ "lib" ]
        [
          userFlakePath
          "${userFlakePath}/private"
        ]
      ).lib;
in
userLib
