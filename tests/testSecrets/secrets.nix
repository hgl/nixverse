{ secrets, ... }:
{
  nodes = {
    node0 = {
      fromShared = secrets.shared;
      # Replaces a secret secrets.yaml defines.
      replaced = secrets.shared;
    };
    groupNode0 = {
      fromShared = secrets.shared;
      overridden = "nix";
    };
  };
}
