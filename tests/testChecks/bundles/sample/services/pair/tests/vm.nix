# A role on a machine of a NixOS test.
{ services', ... }:
{
  name = "pair";
  nodes.machine.imports = [ services'.pair.config.roles.held ];
  testScript = "";
}
