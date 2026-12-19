{
  lib,
  my,
  ...
}:
{
  environment.etc."${my.service.name}-client".text = "client of ${
    lib.concatStringsSep "," (lib.attrNames my.service.nodes.server)
  }";
}
