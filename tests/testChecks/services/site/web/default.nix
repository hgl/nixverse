# What it gets, for the test to check: the service's label, the hosts playing
# this role, the host's name, and a file of the host's.
{
  lib,
  my,
  ...
}:
{
  environment.etc.site-out.text = "${my.service.config.label}.${
    lib.concatStringsSep "+" (lib.attrNames my.service.nodes.web)
  }.${my.node.name}.${lib.trim (builtins.readFile "${my.node.path}/tag")}";
}
