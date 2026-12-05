{
  lib,
  nodes,
  services',
  ...
}:
{
  imports = [
    services'.pair.config.roles.client
  ];
  # What it sees of the nodes.
  environment.etc.nodes.text = builtins.toJSON {
    hosts = lib.attrNames nodes.hosts;
    groups = lib.attrNames nodes.groups;
    current = nodes.current.name;
    rootModule = lib.attrNames nodes.modules.rootModule.hosts;
    privateModule = lib.attrNames nodes.modules.privateModule.hosts;
    pairServer = lib.attrNames nodes.services.pair.roles.server.hosts;
  };
}
