# What it gets, for the test to check: the service's label, the hosts playing
# this role, the host's name, and a file of the host's.
{
  lib,
  my,
  service,
  ...
}:
{
  environment.etc.site-out.text = "${service.config.label}.${
    lib.concatStringsSep "+" (lib.attrNames my.nodes.services.${service.name}.roles.web.hosts)
  }.${my.nodes.current.name}.${lib.trim (builtins.readFile "${my.nodes.current.path}/tag")}";
}
