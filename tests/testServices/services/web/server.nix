{
  lib,
  my,
  ...
}:
{
  environment.etc."${my.service.name}-server".text =
    "${my.service.config.greeting} from ${my.node.name} as ${my.service.config.label}, clients: ${
      lib.concatStringsSep "," (lib.attrNames my.service.nodes.client)
    }";
}
