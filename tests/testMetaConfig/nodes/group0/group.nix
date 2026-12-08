{
  common =
    { lib, ... }:
    {
      options.foo = lib.mkOption {
        type = lib.types.attrsOf lib.types.int;
      };
      config = {
        system = lib.mkDefault "x86_64-linux";
        channel = lib.mkDefault "unstable";
        foo = {
          group0 = 1;
        };
      };
    };
  groupNode0 = {
    system = "aarch64-darwin";
  };
  node0 = {
    foo = {
      node0 = 1;
    };
  };
  args =
    {
      lib,
      my,
      ...
    }:
    {
      deploy.targetHost = "${toString (lib ? concatLines)} ${my.lib.bar} ${
        toString (my.inputs' ? nixpkgs)
      } ${my.nodes.current.name} ${my.nodes.current.config.nixpkgs.hostPlatform.system}";
    };
}
