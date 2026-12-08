# Packages from the flake and from bundles are all in my.pkgs.
{ my }: "${my.pkgs.rootPkg} ${my.pkgs.extra} ${my.pkgs.folderOnlyPkg}"
