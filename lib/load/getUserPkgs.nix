# The custom packages in `pkgs`, built with a nixpkgs, which configurations get
# as `pkgs'`. A private package replaces the public one with the same name.
# Bundles' packages build on these, so these can't use them; see
# getUserBundles.
{
  lib,
  lib',
  self,
  getUserInputs,
  userFlakePath,
}:
channel: pkgs:
let
  system = pkgs.stdenv.hostPlatform.system;
  os = if pkgs.stdenv.hostPlatform.isDarwin then "darwin" else "nixos";
  inputs' = getUserInputs {
    inherit
      system
      channel
      os
      ;
    moduleType = os;
  };
  callPackage = pkgs.newScope {
    inherit lib' inputs' pkgs';
    nixverse = self.packages.${system}.nixverse;
  };
  pkgs' = lib.mapAttrs (name: paths: callPackage (lib.head paths) { }) (
    lib'.genImportPathAttrs [
      "${userFlakePath}/private/pkgs"
      "${userFlakePath}/pkgs"
    ]
  );
in
pkgs'
