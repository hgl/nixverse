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
  # Profile `main` is mapped to the user name set on the node, and config from
  # the group and the node is merged under that name.
  node1-home = {
    expr = nodes.node1.config.home-manager.users.bob.baz;
    expected = {
      group0 = 1;
      node1 = 1;
    };
  };
  node1-users = {
    expr = builtins.attrNames nodes.node1.config.home-manager.users;
    expected = [ "bob" ];
  };
  node1-meta = {
    expr = nodes.node1.users.main.name;
    expected = "bob";
  };
  # The group default applies when the node doesn't override it.
  node2-home = {
    expr = nodes.node2.config.home-manager.users.alice.baz;
    expected = {
      group0 = 1;
    };
  };
  node2-meta = {
    expr = nodes.node2.users.main.name;
    expected = "alice";
  };
  # A disabled profile is not applied.
  node3-disabled = {
    expr = nodes.node3.config ? home-manager;
    expected = false;
  };
  # Two profiles can't map to the same user name.
  node4-collision = {
    expr = builtins.attrNames nodes.node4.config.home-manager.users;
    expectedError = {
      type = "ThrownError";
      msg = "Host `node4` maps multiple user profiles to the same user name: main, other -> alice";
    };
  };
}
