{ my, ... }:
{
  nodes = {
    node0 = {
      fromShared = my.secrets.shared;
      # Replaces a secret secrets.yaml defines.
      replaced = my.secrets.shared;
    };
    groupNode0 = {
      fromShared = my.secrets.shared;
      overridden = "nix";
    };
  };
}
