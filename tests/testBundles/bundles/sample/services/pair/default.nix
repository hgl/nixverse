{ lib, ... }:
{
  options.greeting = lib.mkOption {
    type = lib.types.str;
    default = "public";
  };
  config.roles = {
    server = ./server.nix;
    client = ./client.nix;
  };
}
