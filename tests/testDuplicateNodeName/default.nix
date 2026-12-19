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
  duplicateGroupName = {
    expr = outputs.nixverse.nodes.web;
    expectedError = {
      type = "ThrownError";
      msg = "Duplicate node name `web` at `nodes/eu/nodes/web` and `nodes/us/nodes/web`";
    };
  };
}
