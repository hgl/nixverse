{ lib, my, ... }:
{
  deploy.targetHost = "${toString (lib ? concatLines)} ${my.lib.bar} ${
    toString (my.inputs' ? nixpkgs)
  } ${my.node.name} ${my.node.meta.os} ${my.node.config.nixpkgs.hostPlatform.system}";
}
