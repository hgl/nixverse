{
  lib,
  my,
  service,
  ...
}:
{
  environment.etc."${service.name}-server".text =
    "${service.config.greeting} from ${my.nodes.current.name} as ${service.config.label}, clients: ${
      lib.concatStringsSep "," (lib.attrNames my.nodes.services.${service.name}.roles.client.hosts)
    }";
}
