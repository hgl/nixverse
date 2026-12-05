{
  lib,
  nodes,
  service,
  ...
}:
{
  environment.etc."${service.name}-server".text =
    "${service.config.greeting} from ${nodes.current.name} as ${service.config.label}, clients: ${
      lib.concatStringsSep "," (lib.attrNames nodes.services.${service.name}.roles.client.hosts)
    }";
}
