{ lib, ... }:
{
  system = lib.mkDefault "x86_64-linux";
  channel = lib.mkDefault "unstable";
  users.main.name = lib.mkDefault "alice";
}
