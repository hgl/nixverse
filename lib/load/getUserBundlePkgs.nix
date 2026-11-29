# Each bundle's packages, built with a nixpkgs, as `<bundle>.pkgs`, which is
# where configurations get them in `bundles'`. A private package replaces the
# public one with the same name.
#
# Bundles' packages build on the custom packages in `pkgs`: they get them as
# `pkgs'`, and each other as `bundles'`, which only has packages there.
{
  lib,
  lib',
  self,
  userFlakePath,
  userBundleNames,
}:
{
  # What the packages get as `inputs'`, the nixpkgs to build them with, and
  # the custom packages they build on.
  inputs',
  pkgs,
  pkgs',
}:
let
  callPackage = pkgs.newScope {
    inherit
      lib'
      inputs'
      pkgs'
      bundles'
      ;
    nixverse = self.packages.${pkgs.stdenv.hostPlatform.system}.nixverse;
  };
  bundles' = lib.genAttrs userBundleNames (bundleName: {
    pkgs = lib.mapAttrs (name: paths: callPackage (lib.head paths) { }) (
      lib'.genImportPathAttrs [
        "${userFlakePath}/private/bundles/${bundleName}/pkgs"
        "${userFlakePath}/bundles/${bundleName}/pkgs"
      ]
    );
  });
in
bundles'
