{
  lib,
  lib',
  inputs,
  userFlakePath,
  userNodes,
  getUserInputs,
  getUserArtifacts,
}:
let
  inherit (userNodes) nodes;
  # The directories of the groups a node is in, the closest first.
  getGroupDirs =
    node: if node.parent == null then [ ] else [ node.parent.dir ] ++ getGroupDirs node.parent;
  getHostNames =
    nodeNames:
    lib.attrNames (
      lib.mergeAttrsList (
        map (
          nodeName:
          let
            node = nodes.${nodeName};
          in
          assert lib.assertMsg (lib.hasAttr nodeName nodes) "Unknown node ${nodeName}";
          {
            host = {
              ${nodeName} = true;
            };
            group = lib.mapAttrs (nodeName: node: true) node.hosts;
          }
          .${node.type}
        ) nodeNames
      )
    );
in
{
  inherit getHostNames;
}
// import ./node.nix {
  inherit
    lib
    nodes
    userFlakePath
    getGroupDirs
    ;
}
// import ./secrets.nix { inherit lib nodes; }
// import ./artifacts.nix {
  inherit
    lib
    lib'
    inputs
    userNodes
    getUserInputs
    getUserArtifacts
    getGroupDirs
    getHostNames
    ;
}
