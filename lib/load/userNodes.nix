# What configurations, outputs, secrets and `nixverse eval` get as `my.nodes`
# and `my.nodesBy` (see mkNodes): every host and group in `nodes`, and hosts,
# groups, service roles and modules indexed in `nodesBy`.
{
  lib,
  lib',
  userFlakePath,
  userLib,
  getUserInputs,
  userModules,
  getUserPkgs,
  userServices,
  getUserArtifacts,
}:
let
  metaDefsAt =
    dir:
    map
      (file: {
        inherit file;
        value = import file;
      })
      (
        lib'.optionalPath "${userFlakePath}/${dir}/meta.nix"
        ++ lib'.optionalPath "${userFlakePath}/private/${dir}/meta.nix"
      );

  subdirNamesAt =
    dir:
    let
      readDirs =
        base:
        lib.optionals (lib.pathExists base) (
          lib.attrNames (
            lib.filterAttrs (_: type: type == "directory") (builtins.readDir base)
          )
        );
    in
    lib.sort builtins.lessThan (
      lib.unique (readDirs "${userFlakePath}/${dir}" ++ readDirs "${userFlakePath}/private/${dir}")
    );

  hasConfigAt =
    dir:
    lib.pathExists "${userFlakePath}/${dir}/configuration.nix"
    || lib.pathExists "${userFlakePath}/private/${dir}/configuration.nix";

  validateName =
    name: dir:
    let
      displayPath =
        if lib.pathExists "${userFlakePath}/${dir}" then
          "${userFlakePath}/${dir}"
        else
          "${userFlakePath}/private/${dir}";
    in
    assert lib.assertMsg (
      lib.match "[^[:space:]._]+" name != null
    ) "Node name cannot contain any space, . (dot) or _ (underscore): ${displayPath}";
    true;

  # Recursively walk a `nodes` container directory (`nodes` or `<group>/nodes`).
  walkNodesDir =
    {
      nodesDir,
      parentName,
      ancestorMetaDefs,
    }:
    lib.concatMap (
      name:
      let
        childDir = "${nodesDir}/${name}";
        childMetaDefs = ancestorMetaDefs ++ metaDefsAt childDir;
        descendants = walkNodesDir {
          nodesDir = "${childDir}/nodes";
          parentName = name;
          ancestorMetaDefs = childMetaDefs;
        };
      in
      if descendants != [ ] then
        let
          childNames = map (entry: entry.name) (lib.filter (entry: entry.parentName == name) descendants);
        in
        assert validateName name childDir;
        [
          {
            type = "group";
            inherit name parentName childNames;
            dir = childDir;
            path = "${userFlakePath}/${childDir}";
            privatePath = "${userFlakePath}/private/${childDir}";
          }
        ]
        ++ descendants
      else if hasConfigAt childDir then
        assert validateName name childDir;
        [
          {
            type = "host";
            inherit name parentName;
            dir = childDir;
            path = "${userFlakePath}/${childDir}";
            privatePath = "${userFlakePath}/private/${childDir}";
            defs = childMetaDefs;
          }
        ]
      else
        [ ]
    ) (subdirNamesAt nodesDir);

  rawNodes = lib.mapAttrs (
    name: list:
    assert lib.assertMsg (lib.length list == 1)
      "Duplicate node name `${name}` at `${(lib.elemAt list 0).dir}` and `${(lib.elemAt list 1).dir}`";
    lib.head list
  ) (lib.groupBy (entry: entry.name) (walkNodesDir {
    nodesDir = "nodes";
    parentName = null;
    ancestorMetaDefs = metaDefsAt "nodes";
  }));

  mkNodes = import ./mkNodes.nix {
    inherit
      lib
      lib'
      userServices
      userModules
      ;
  };
  hosts = lib.mapAttrs (
    _: rawNode:
    import ./host.nix {
      inherit
        lib
        lib'
        userFlakePath
        userLib
        userModules
        getUserPkgs
        userServices
        getUserArtifacts
        rawNode
        getUserInputs
        userNodes
        ;
    }
  ) (lib.filterAttrs (_: rawNode: rawNode.type == "host") rawNodes);
  groups = lib.mapAttrs (
    _: rawNode:
    import ./group.nix {
      inherit
        lib
        userNodes
        rawNode
        ;
    }
  ) (lib.filterAttrs (_: rawNode: rawNode.type == "group") rawNodes);
  userNodes = mkNodes {
    inherit hosts groups;
    graphs = lib.mapAttrs (_: host: host.graph) hosts;
  };
in
userNodes
