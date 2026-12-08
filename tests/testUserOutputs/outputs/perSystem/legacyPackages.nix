{
  lib,
  my,
  pkgs,
  ...
}:
{
  bar = pkgs ? gawk;
  perSystemPkgs' = my.outputs'.packages.foo;
  perSystemDevShellPackages' = lib.sort builtins.lessThan (
    map (package: package.pname or package.name) my.outputs'.devShellPackages
  );
  perSystemArgPkgs' = my.pkgs.foo;
}
