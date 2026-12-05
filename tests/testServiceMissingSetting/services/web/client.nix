{
  lib,
  nodes,
  service,
  ...
}:
{
  environment.etc."${service.name}-client".text = "client of ${
    lib.concatStringsSep "," (lib.attrNames nodes.services.${service.name}.roles.server.hosts)
  }";
}
