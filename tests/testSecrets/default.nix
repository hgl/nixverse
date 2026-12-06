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
  inherit (outputs.nixverse) getSecrets getNodesSecrets;
  # What secrets.yaml decrypts to.
  secrets = getSecrets {
    shared = "shared";
    nodes = {
      node0 = {
        own = "node0";
        replaced = "yaml";
      };
      group0 = {
        fromGroup = "group0";
        _hidden = "hidden";
      };
      groupNode0.overridden = "yaml";
    };
  };
in
{
  # secrets.nix is merged over secrets.yaml, and each node gets its own
  # secrets along with its groups'.
  nodes = {
    expr = lib.getAttrs [ "node0" "groupNode0" "groupNode1" ] secrets.config.nodes;
    expected = {
      node0 = {
        own = "node0";
        fromShared = "shared";
        replaced = "shared";
      };
      groupNode0 = {
        fromGroup = "group0";
        _hidden = "hidden";
        fromShared = "shared";
        overridden = "nix";
      };
      groupNode1 = {
        fromGroup = "group0";
        _hidden = "hidden";
      };
    };
  };
  nodeNames = {
    expr = secrets.nodeNames;
    expected = [
      "groupNode0"
      "groupNode1"
      "node0"
    ];
  };
  # A secret outside `nodes` reaches only the nodes it's assigned to.
  nodeFiles = {
    expr = lib.mapAttrs (_: files: builtins.fromJSON files."secrets.json") (
      getNodesSecrets secrets.config [
        "node0"
        "groupNode1"
      ]
    );
    expected = {
      node0 = {
        own = "node0";
        fromShared = "shared";
        replaced = "shared";
      };
      groupNode1 = {
        fromGroup = "group0";
      };
    };
  };
}
