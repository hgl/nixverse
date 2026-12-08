{
  lib,
  my,
  service,
  ...
}:
{
  environment.etc."${service.name}-client".text = "client of ${
    lib.concatStringsSep "," (lib.attrNames my.nodes.services.${service.name}.roles.server.hosts)
  }";
}
