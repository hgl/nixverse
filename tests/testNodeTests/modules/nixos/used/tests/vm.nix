# A NixOS test module, as in nixpkgs' nixos/tests.
{ node, ... }:
{
  name = "vm-${node.name}";
  nodes.machine = { };
  testScript = "";
}
