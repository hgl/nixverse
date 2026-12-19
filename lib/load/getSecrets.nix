{
  lib,
  lib',
  inputs,
  userLib,
  userFlakePath,
  userNodes,
}:
# The decrypted content of secrets.yaml.
data:
let
  inherit (userNodes) nodes nodesBy;
  overlayPath =
    let
      paths =
        lib'.optionalPath "${userFlakePath}/secrets.nix"
        ++ lib'.optionalPath "${userFlakePath}/private/secrets.nix";
      n = lib.length paths;
      path = lib.head paths;
    in
    assert lib.assertMsg (n <= 1) "Both ${path} and ${lib.elemAt paths 1} exist, only one is allowed";
    if n == 0 then null else path;
  # secrets.nix assigns secrets that secrets.yaml defines once to the nodes
  # using them. It's merged over secrets.yaml, and gets the result as
  # `my.secrets`.
  overlay =
    if overlayPath == null then
      { }
    else
      lib.toFunction (import overlayPath) {
        lib = inputs.nixpkgs-unstable.lib;
        my = {
          lib = userLib;
          inherit
            inputs
            nodes
            nodesBy
            secrets
            ;
        };
      };
  secrets =
    (lib.evalModules {
      modules = [
        ./modules/nixos/secrets.nix
        {
          config = lib.recursiveUpdate data overlay;
        }
      ];
    }).config;
  nodeNameAttrs = lib.concatMapAttrs (
    nodeName: _:
    let
      node = nodes.${nodeName};
    in
    {
      host = {
        ${nodeName} = true;
      };
      group = lib.mapAttrs (_: _: true) node.hosts;
    }
    .${node.type}
  ) secrets.nodes;
  ancestors = node: if node.parent == null then [ ] else ancestors node.parent ++ [ node.parent ];
  nodesSecrets = lib.mapAttrs (
    nodeName: _:
    builtins.foldl' (
      acc: name: lib.recursiveUpdate acc (secrets.nodes.${name} or { })
    ) { } (map (g: g.name) (ancestors nodes.${nodeName}) ++ [ nodeName ])
  ) nodeNameAttrs;
in
{
  config = secrets // {
    nodes = secrets.nodes // nodesSecrets;
  };
  nodeNames = lib.attrNames nodeNameAttrs;
}
