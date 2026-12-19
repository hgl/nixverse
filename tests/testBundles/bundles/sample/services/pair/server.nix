{
  lib,
  my,
  ...
}:
{
  environment.etc.pair-server.text = "${my.service.config.greeting} server, clients: ${lib.concatStringsSep "," (lib.attrNames my.service.nodes.client)}";
}
