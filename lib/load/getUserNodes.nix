# What configurations, outputs, secrets and `nixverse eval` get as `my.nodes`
# (see mkNodes): the hosts and the groups, and which hosts play each role and
# import each module. Given the name of a host as `current`, they also have
# that host as `my.nodes.current`, which is what the host's configurations
# get.
{
  lib,
  lib',
  userFlakePath,
  userLib,
  getUserInputs,
  getUserModules,
  getUserPkgs,
  userServices,
  rawNodes,
}:
let
  mkNodes = import ./mkNodes.nix {
    inherit
      lib
      userServices
      getUserModules
      ;
  };
  records = lib.mapAttrs (
    _: rawNode:
    {
      host = import ./host.nix {
        inherit
          lib
          lib'
          userFlakePath
          userLib
          getUserModules
          getUserPkgs
          userServices
          rawNode
          getUserInputs
          getUserNodes
          ;
      };
      group = import ./group.nix {
        inherit
          lib
          lib'
          userNodes
          rawNode
          ;
      };
    }
    .${rawNode.type}
  ) rawNodes;
  # By the raw nodes' types, so that a record is only evaluated once it's
  # used.
  ofType = type: lib.filterAttrs (name: _: rawNodes.${name}.type == type) records;
  hosts = ofType "host";
  userNodes = mkNodes {
    inherit hosts;
    groups = ofType "group";
    graphs = lib.mapAttrs (_: host: host.graph) hosts;
  };
  getUserNodes =
    {
      current ? null,
    }:
    userNodes
    // lib.optionalAttrs (current != null) {
      current = userNodes.hosts.${current};
    };
in
getUserNodes
