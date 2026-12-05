{ pkgs', ... }:
{
  environment.systemPackages = [ pkgs'.same ];
}
