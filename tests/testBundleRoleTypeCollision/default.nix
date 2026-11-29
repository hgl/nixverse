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
  osTypeRoleCollision = {
    expr = outputs.nixverse.nodes.node0.config.networking.hostName;
    expectedError = {
      type = "ThrownError";
      msg = "Role `collide` exists in both `bundles/sample/roles/collide/os` and `bundles/sample/roles/collide/nixos`";
    };
  };
}
