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
  inherit (outputs.nixverse) nodes;
in
{
  missingSetting = {
    expr = nodes.node0.config.environment.etc.web-server.text;
    expectedError = {
      type = "ThrownError";
      msg = "The option `greeting' was accessed but has no value defined";
    };
  };
}
