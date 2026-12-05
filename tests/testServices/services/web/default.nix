# A service for others to build on: `greeting` has no default.
{ lib, name, ... }:
{
  options = {
    greeting = lib.mkOption { type = lib.types.str; };
    label = lib.mkOption {
      type = lib.types.str;
      default = "web-${name}";
    };
  };
  config.roles = {
    server = ./server.nix;
    client = ./client.nix;
  };
}
