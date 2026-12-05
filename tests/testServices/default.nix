{
  lib,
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
  etc =
    node:
    lib.mapAttrs (_: file: file.text) (
      lib.filterAttrs (
        name: _:
        lib.elem name [
          "hello-server"
          "hello-client"
          "hi-server"
          "hi-client"
          "hi-extra"
          "lonely-server"
          "plain"
          "hello-label"
          "named"
        ]
      ) nodes.${node}.config.environment.etc
    );
in
{
  # The roles of the extended instance get its settings, and the original
  # keeps its own.
  extendModules = {
    expr = builtins.fromJSON nodes.node1.config.environment.etc.hello-extended.text;
    expected = {
      label = "extended";
      # A service's name, by default.
      name = "hello";
      server = "hello from probe as extended, clients: node1";
      original = "hello from probe as web-hello, clients: node1";
    };
  };
  services = {
    expr = {
      node0 = etc "node0";
      node1 = etc "node1";
      node2 = etc "node2";
    };
    expected = {
      node0 = {
        hello-server = "hello from node0 as web-hello, clients: node1";
        hi-server = "hi from node0 as custom, clients: node0";
        hi-client = "client of node0";
        hi-extra = "extra for hi";
        plain = "plain";
      };
      node1 = {
        hello-client = "client of node0";
        hello-label = "web-hello";
      };
      node2 = {
        lonely-server = "hey from node2 as web-lonely, clients: ";
        named = "named, named as renamed";
      };
    };
  };
}
