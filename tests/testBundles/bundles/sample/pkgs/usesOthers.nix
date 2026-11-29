{
  pkgs',
  bundles',
}:
"${pkgs'.pkg} ${bundles'.sample.pkgs.extra} ${bundles'.folderOnly.pkgs.folderOnlyPkg}"
