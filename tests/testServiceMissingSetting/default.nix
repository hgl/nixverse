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
  # The hosts and groups, by name.
  nodes = outputs.nixverse.nodes.hosts // outputs.nixverse.nodes.groups;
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
