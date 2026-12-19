{
  my,
  ...
}:
{
  x86_64-linux = {
    foo = my.inputs ? nixpkgs-unstable;
    nodePkgs = my.nodes.node0.pkgs ? gawk;
    nodePkgs' = my.nodes.node0.my.pkgs.foo;
    nodeLib = my.nodes.node0.lib ? concatLines;
    nodeLib' = my.nodes.node0.my.lib == { };
  };
}
