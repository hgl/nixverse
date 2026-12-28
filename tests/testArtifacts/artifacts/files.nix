# Only built for the hosts using it.
{ mkArtifact }:
mkArtifact {
  name = "files";
  outputs.out = "fs";
  buildCommand = ''
    mkdir -p $out/etc
    echo data >$out/etc/files.conf
  '';
}
