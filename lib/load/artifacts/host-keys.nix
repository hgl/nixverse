# The keys Nixverse makes for each NixOS host:
#
#   ssh-host-key  its SSH host key, which is post-quantum
#   age-key       the key its secrets are encrypted to, which is post-quantum too
#
# A host gets them by having them in system.extraDependencies, which one with
# sops-nix secrets does by itself (see host.nix). The keys of the hosts that
# don't aren't built.
{
  lib,
  mkHostArtifact,
  my,
  age,
  openssh,
}:
let
  # Only for NixOS hosts.
  mkHostKey =
    args:
    let
      artifact = mkHostArtifact args;
    in
    artifact
    // {
      hosts = lib.filterAttrs (
        hostName: _: my.nodesBy.hosts.${hostName}.meta.os or null == "nixos"
      ) artifact.hosts;
    };
in
{
  ssh-host-key = mkHostKey {
    name = "ssh-host-key";
    outputs = {
      out = "secret-fs";
      # The host gets it too, in place of that of a key it may have generated.
      pubkey = "private-fs";
    };
    nativeBuildInputs = [ openssh ];
    buildCommand = ''
      key=etc/ssh/ssh_host_mldsa44_ed25519_key
      mkdir -p {$out,$pubkey}/etc/ssh
      ssh-keygen -q -t mldsa44-ed25519 -N "" -C "" -f $out/$key
      mv $out/$key.pub $pubkey/$key.pub
    '';
  };
  age-key = mkHostKey {
    name = "age-key";
    outputs = {
      out = "secret-fs";
      recipient = "private";
    };
    nativeBuildInputs = [ age ];
    buildCommand = ''
      key=$out/etc/sops/age/key.txt
      mkdir -p $out/etc/sops/age
      age-keygen -pq -o $key 2>/dev/null
      age-keygen -y -o $recipient $key
    '';
  };
}
