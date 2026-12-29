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
  node0 = {
    expr = nodes.node0.config.foo;
    expected = {
      common = 1;
      commonPriv = 1;
      group0 = 1;
      group0hw = 1;
      group0dc = 1;
      sub0 = 1;
      sub0priv = 1;
      node0 = 1;
      node0hw = 1;
      node0dc = 1;
      group0priv = 1;
      node0priv = 1;
    };
  };
  groupNode0 = {
    expr = nodes.groupNode0.config.foo;
    expected = {
      common = 1;
      commonPriv = 1;
      group0 = 1;
      group0hw = 1;
      group0dc = 1;
      groupNode0 = 1;
      groupNode0hw = 1;
      groupNode0dc = 1;
      group0priv = 1;
      groupNode0priv = 1;
    };
  };
  node0-home = {
    expr = nodes.node0.config.home-manager.users.bar.baz;
    expected = {
      group0 = 1;
      sub0 = 1;
      node0 = 1;
    };
  };
  groupNode0-home = {
    expr = nodes.groupNode0.config.home-manager.users.bar.baz;
    expected = {
      group0 = 1;
      groupNode0 = 1;
    };
  };
  # Where a node's files are, in the flake.
  dirs = {
    expr = {
      node0 = nodes.node0.dir;
      groupNode0 = nodes.groupNode0.dir;
    };
    expected = {
      node0 = "nodes/group0/nodes/sub0/nodes/node0";
      groupNode0 = "nodes/group0/nodes/groupNode0";
    };
  };
}
