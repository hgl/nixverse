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
  # The hosts and groups, by name.
  nodes = outputs.nixverse.nodes.hosts // outputs.nixverse.nodes.groups;
  sopsFile =
    node: file:
    let
      path = toString node.config.sops.defaultSopsFile;
    in
    {
      name = lib.concatStringsSep "-" (lib.drop 1 (lib.splitString "-" (baseNameOf path)));
      inSource = lib.hasPrefix "${userFlake}" path;
      sameContent = builtins.readFile path == builtins.readFile "${userFlake}/nodes/${file}";
    };
in
{
  # The node's file, copied into the store on its own rather than referred to
  # inside the flake's source, which would make the host refer to the whole
  # repository.
  node0 = {
    expr = sopsFile nodes.node0 "node0/secrets/default.yaml";
    expected = {
      name = "node0-secrets.yaml";
      inSource = false;
      sameContent = true;
    };
  };
  groupNode0 = {
    expr = sopsFile nodes.groupNode0 "group0/groupNode0/secrets/default.yaml";
    expected = {
      name = "groupNode0-secrets.yaml";
      inSource = false;
      sameContent = true;
    };
  };
}
