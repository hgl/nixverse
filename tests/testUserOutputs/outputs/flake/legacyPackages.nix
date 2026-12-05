{
  inputs,
  nodes,
  ...
}:
{
  x86_64-linux = {
    foo = inputs ? nixpkgs-unstable;
    nodePkgs = nodes.hosts.node0.pkgs ? gawk;
    nodePkgs' = nodes.hosts.node0.pkgs'.foo;
    nodeLib = nodes.hosts.node0.lib ? concatLines;
    nodeLib' = nodes.hosts.node0.lib' == { };
  };
}
