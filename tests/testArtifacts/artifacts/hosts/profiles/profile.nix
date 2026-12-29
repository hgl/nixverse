# A directory, in the default output's place.
{ mkArtifact, my }:
mkArtifact {
  name = "profile";
  outputs = {
    out = "public";
    copy = "build";
  };
  buildCommand = ''
    mkdir $out
    cat ${my.artifacts.ca.cert.path} >$out/profile.conf
    cp $out/profile.conf $copy
  '';
}
