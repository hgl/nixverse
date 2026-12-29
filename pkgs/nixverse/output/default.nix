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
    getHostNames
    ;
}
