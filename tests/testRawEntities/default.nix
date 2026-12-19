{
  lib,
  lib',
  userFlake,
  ...
}:
let
  outputs = lib'.load {
    inputs = userFlake.inputs // {
      self = userFlake;
    };
    flakePath = userFlake.outPath;
  };
  inherit (outputs.nixverse) nodes;
  summarize =
    node:
    {
      inherit (node)
        type
        name
        dir
        path
        privatePath
        ;
      parent = if node.parent == null then null else node.parent.name;
      groups = lib.attrNames node.groups;
    }
    // lib.optionalAttrs (node.type == "group") {
      children = lib.attrNames node.children;
      descendants = lib.attrNames node.descendants;
      hosts = lib.attrNames node.hosts;
    };
in
{
  nodes = {
    expr = lib.mapAttrs (_: summarize) nodes;
    expected = {
      node0 = {
        type = "host";
        name = "node0";
        dir = "nodes/node0";
        path = "${userFlake}/nodes/node0";
        privatePath = "${userFlake}/private/nodes/node0";
        parent = null;
        groups = [ ];
      };
      parentGroup0 = {
        type = "group";
        name = "parentGroup0";
        dir = "nodes/parentGroup0";
        path = "${userFlake}/nodes/parentGroup0";
        privatePath = "${userFlake}/private/nodes/parentGroup0";
        parent = null;
        groups = [ ];
        children = [ "group0" ];
        descendants = [
          "group0"
          "subNode0"
        ];
        hosts = [ "subNode0" ];
      };
      group0 = {
        type = "group";
        name = "group0";
        dir = "nodes/parentGroup0/nodes/group0";
        path = "${userFlake}/nodes/parentGroup0/nodes/group0";
        privatePath = "${userFlake}/private/nodes/parentGroup0/nodes/group0";
        parent = "parentGroup0";
        groups = [ "parentGroup0" ];
        children = [ "subNode0" ];
        descendants = [ "subNode0" ];
        hosts = [ "subNode0" ];
      };
      subNode0 = {
        type = "host";
        name = "subNode0";
        dir = "nodes/parentGroup0/nodes/group0/nodes/subNode0";
        path = "${userFlake}/nodes/parentGroup0/nodes/group0/nodes/subNode0";
        privatePath = "${userFlake}/private/nodes/parentGroup0/nodes/group0/nodes/subNode0";
        parent = "group0";
        groups = [
          "group0"
          "parentGroup0"
        ];
      };
      group1 = {
        type = "group";
        name = "group1";
        dir = "nodes/group1";
        path = "${userFlake}/nodes/group1";
        privatePath = "${userFlake}/private/nodes/group1";
        parent = null;
        groups = [ ];
        children = [
          "node1priv"
          "privConfigHost"
        ];
        descendants = [
          "node1priv"
          "privConfigHost"
        ];
        hosts = [
          "node1priv"
          "privConfigHost"
        ];
      };
      privConfigHost = {
        type = "host";
        name = "privConfigHost";
        dir = "nodes/group1/nodes/privConfigHost";
        path = "${userFlake}/nodes/group1/nodes/privConfigHost";
        privatePath = "${userFlake}/private/nodes/group1/nodes/privConfigHost";
        parent = "group1";
        groups = [ "group1" ];
      };
      node1priv = {
        type = "host";
        name = "node1priv";
        dir = "nodes/group1/nodes/node1priv";
        path = "${userFlake}/nodes/group1/nodes/node1priv";
        privatePath = "${userFlake}/private/nodes/group1/nodes/node1priv";
        parent = "group1";
        groups = [ "group1" ];
      };
    };
  };
}
