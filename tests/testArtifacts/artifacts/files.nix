# Only built for the hosts using it.
{ mkArtifact }:
mkArtifact {
  name = "files";
  outputs = {
    out = "build-fs";
    open = "fs";
  };
  buildCommand = ''
    mkdir -p {$out,$open}/etc
    echo data >$out/etc/files.conf
    echo data >$open/etc/open.conf
  '';
}
