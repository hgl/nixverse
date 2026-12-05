{
  lib',
  userFlake,
  ...
}:
let
  outputs = lib'.load {
    inputs = userFlake.inputs // {
      self = userFlake;
    };
    flakePath = userFlake.outPath;
  };
in
{
  # The flake and its bundles share one namespace.
  packageCollision = {
    expr = outputs.nixverse.nodes.hosts.node0.config.environment.systemPackages;
    expectedError = {
      type = "ThrownError";
      msg = "Package `same` exists in both `pkgs/same.nix` and `bundles/sample/pkgs/same.nix`";
    };
  };
}
