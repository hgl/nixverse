{
  lib,
  my,
  ...
}:
let
  hasNodeAttr = name: if builtins.hasAttr name my.nodes.current then "true" else "false";
in
{
  options = {
    pkg = lib.mkOption {
      type = lib.types.str;
    };
    userNodePackages = lib.mkOption {
      type = lib.types.str;
    };
  };

  config = {
    pkg = my.inputs'.sample.packages.pkg;
    userNodePackages = "${hasNodeAttr "pkgs"} ${hasNodeAttr "lib"} ${hasNodeAttr "my"}";
  };
}
