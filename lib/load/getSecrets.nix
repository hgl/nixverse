{
  lib,
  lib',
  inputs,
  userLib,
  userFlakePath,
  rawNodes,
  userNodes,
}:
# The decrypted content of secrets.yaml.
data:
let
  # The hosts and groups, by name.
  nodes = userNodes.hosts // userNodes.groups;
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
          nodes = userNodes;
          inherit inputs secrets;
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
      group = lib.mapAttrs (nodeName: node: true) node.hosts;
    }
    .${node.type}
  ) secrets.nodes;
  nodesSecrets = lib.mapAttrs (
    nodeName: _:
    rawNodes.${nodeName}.recursiveFoldParentNames (
      acc: parentNames: _:
      lib.recursiveUpdate (builtins.foldl' (
        acc: parentName: lib.recursiveUpdate acc secrets.nodes.${parentName} or { }
      ) { } parentNames) acc
    ) secrets.nodes.${nodeName} or { }
  ) nodeNameAttrs;
in
{
  config = secrets // {
    nodes = secrets.nodes // nodesSecrets;
  };
  nodeNames = lib.attrNames nodeNameAttrs;
}
