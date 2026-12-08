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
    hosts = lib.attrNames my.nodes.hosts;
    groups = lib.attrNames my.nodes.groups;
    current = my.nodes.current.name;
    rootModule = lib.attrNames my.nodes.modules.rootModule.hosts;
    privateModule = lib.attrNames my.nodes.modules.privateModule.hosts;
    pairServer = lib.attrNames my.nodes.services.pair.roles.server.hosts;
  };
}
