# What it gets, for the test to check: the service's label, the hosts playing
# this role, the host's name, and a file of the host's.
{
  lib,
  nodes,
  service,
  ...
}:
{
  environment.etc.site-out.text = "${service.config.label}.${
    lib.concatStringsSep "+" (lib.attrNames nodes.services.${service.name}.roles.web.hosts)
  }.${nodes.current.name}.${lib.trim (builtins.readFile "${nodes.current.path}/tag")}";
}
