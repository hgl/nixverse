# Packages from the flake and from bundles are all in pkgs'.
{ pkgs' }: "${pkgs'.rootPkg} ${pkgs'.extra} ${pkgs'.folderOnlyPkg}"
