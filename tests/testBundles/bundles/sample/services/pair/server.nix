{
  lib,
  my,
  service,
  ...
}:
{
  environment.etc.pair-server.text = "${service.config.greeting} server, clients: ${lib.concatStringsSep "," (lib.attrNames my.nodes.services.pair.roles.client.hosts)}";
}
