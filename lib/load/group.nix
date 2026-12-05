{
  lib,
  lib',
  userNodes,
  rawNode,
}:
let
  nodeOrGroup = name: userNodes.hosts.${name} or userNodes.groups.${name};
in
lib.removeAttrs rawNode [
  "parentNames"
  "groupNames"
  "childNames"
  "descendantNames"
  "hostNames"
  "recursiveFoldParentNames"
  "recursiveFoldChildNames"
]
// {
  parents = lib.genAttrs rawNode.parentNames (name: userNodes.groups.${name});
  groups = lib.genAttrs rawNode.groupNames (name: userNodes.groups.${name});
  children = lib.genAttrs rawNode.childNames (name: nodeOrGroup name);
  descendants = lib.genAttrs rawNode.descendantNames (name: nodeOrGroup name);
  hosts = lib.genAttrs rawNode.hostNames (name: userNodes.hosts.${name});
}
