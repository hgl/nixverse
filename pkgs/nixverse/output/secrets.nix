{
  lib,
  nodes,
}:
{
  # For each host, a directory for encrypt_nodes_secrets, with its secrets, and
  # its directory in the flake.
  getNodesSecrets =
    secrets: nodeNames:
    let
      removeHiddenSecrets =
        attrs:
        if lib.isAttrs attrs then
          lib.concatMapAttrs (
            k: v:
            let
              removed = removeHiddenSecrets v;
            in
            lib.optionalAttrs (!lib.hasPrefix "_" k && removed != { }) { ${k} = removed; }
          ) attrs
        else if lib.isList attrs then
          map removeHiddenSecrets attrs
        else
          attrs;
    in
    lib.genAttrs nodeNames (nodeName: {
      inherit (nodes.${nodeName}) dir;
      "secrets.json" = builtins.toJSON (removeHiddenSecrets (secrets.nodes.${nodeName}));
    });
}
