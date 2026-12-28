{
  lib,
  my,
  ...
}:
{
  imports = [
    my.services.pair.config.roles.client
  ];
  # What it sees of the nodes.
  environment.etc.nodes.text = builtins.toJSON {
    hosts = lib.attrNames my.nodesBy.hosts;
    groups = lib.attrNames my.nodesBy.groups;
    current = my.node.name;
    rootModule = lib.attrNames my.nodesBy.modules.rootModule;
    privateModule = lib.attrNames my.nodesBy.modules.privateModule;
    pairServer = lib.attrNames my.nodesBy.services.pair.roles.server;
    node0Modules = lib.attrNames (lib.filterAttrs (_: hosts: hosts ? node0) my.nodesBy.modules);
  };
}
