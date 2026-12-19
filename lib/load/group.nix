{
  lib,
  userNodes,
  rawNode,
}:
let
  inherit (userNodes) nodes;
  parent = if rawNode.parentName == null then null else nodes.${rawNode.parentName};
  children = lib.genAttrs rawNode.childNames (name: nodes.${name});
in
lib.removeAttrs rawNode [
  "parentName"
  "childNames"
]
// {
  inherit parent children;
  groups = if parent == null then { } else parent.groups // { ${parent.name} = parent; };
  descendants =
    children
    // lib.concatMapAttrs (
      _: child: if child.type == "group" then child.descendants else { }
    ) children;
  hosts = lib.concatMapAttrs (
    name: child: if child.type == "host" then { ${name} = child; } else child.hosts
  ) children;
}
