# The packages in `pkgs` directories, the flake's and the bundles', by name
# (see genUserPathAttrs), built with a nixpkgs. A private package replaces the
# public one with the same name.
{
  lib,
  self,
  lib',
  genUserPathAttrs,
}:
# The nixpkgs to build them with as `pkgs`, and what else they get, like
# `inputs'`. They get each other as `pkgs'`.
{ pkgs, ... }@args:
lib.fix (
  pkgs':
  let
    callPackage = pkgs.newScope (
      {
        inherit lib' pkgs';
        nixverse = self.packages.${pkgs.stdenv.hostPlatform.system}.nixverse;
      }
      # Including `pkgs`, which is the same as in the scope already.
      // args
    );
  in
  lib.mapAttrs (name: paths: callPackage (lib.head paths) { }) (genUserPathAttrs "pkgs")
)
