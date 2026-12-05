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
  osTypeModuleCollision = {
    expr = outputs.nixverse.nodes.hosts.node0.config.networking.hostName;
    expectedError = {
      type = "ThrownError";
      msg = "Module `collide` exists in both `modules/os/collide.nix` and `modules/nixos/collide.nix`";
    };
  };
}
