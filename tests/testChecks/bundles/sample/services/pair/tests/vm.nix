# A role on a machine of a NixOS test.
{ my, ... }:
{
  name = "pair";
  nodes.machine.imports = [ my.services.pair.config.roles.held ];
  testScript = "";
}
