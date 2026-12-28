# Uses a public output, but no secret.
{ my, ... }:
{
  nixpkgs.hostPlatform = "x86_64-linux";
  environment.etc."ca.crt".source = my.artifacts.ca.cert.path;
}
