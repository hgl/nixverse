# Its out is a secret, so it stands for that.
{ mkArtifact }:
mkArtifact {
  name = "token";
  outputs.out = "secret";
  buildCommand = "head -c 32 /dev/urandom >$out";
}
