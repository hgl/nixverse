{ config, my, ... }:
{
  nixpkgs.hostPlatform = "x86_64-linux";
  environment.etc."ca.crt".source = my.artifacts.ca.cert.path;
  environment.etc."profile.conf".source = "${my.artifacts.profile.path}/profile.conf";
  system.extraDependencies = [ my.artifacts.files ];
  # Whatever the secret is named, and wherever it goes.
  sops.secrets.serverKey = my.artifacts.server-node0.key.sopsSecret // {
    path = "/run/server.key";
  };
  sops.secrets.plain.sopsFile = builtins.toFile "plain.yaml" "";
  sops.secrets.token = my.artifacts.token.sopsSecret;
  environment.etc."server.key".source = config.sops.secrets.serverKey.path;
}
