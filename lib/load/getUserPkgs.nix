# The packages in `pkgs` directories, the flake's and the bundles', by name
# (see genUserPathAttrs), built with a nixpkgs. A private package replaces the
# public one with the same name.
{
  lib,
  self,
  userLib,
  genUserPathAttrs,
}:
# The nixpkgs to build them with as `pkgs`, and the flake inputs they get as
# `my.inputs'`. They get each other as `my.pkgs`, and the custom lib as
# `my.lib`.
{ pkgs, inputs' }:
lib.fix (
  userPkgs:
  let
    callPackage = pkgs.newScope ({
      my = {
        lib = userLib;
        pkgs = userPkgs;
        inherit inputs';
      };
      nixverse = self.packages.${pkgs.stdenv.hostPlatform.system}.nixverse;
    });
  in
  lib.mapAttrs (name: paths: callPackage (lib.head paths) { }) (genUserPathAttrs "pkgs")
)
