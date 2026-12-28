# One per host, signed by the CA.
{
  lib,
  mkArtifact,
  my,
}:
lib.mapAttrs' (
  name: _:
  lib.nameValuePair name (mkArtifact {
    name = "server-${name}";
    outputs = {
      cert = "public";
      key = "secret";
    };
    buildCommand = ''
      openssl ecparam -genkey -name prime256v1 -noout -out $key
      openssl req -new -key $key -subj /CN=${name} |
        openssl x509 -req -CA ${my.artifacts.ca.cert.path} -CAkey ${my.artifacts.ca.key.path} -out $cert
    '';
    checkPhase = ''
      test -s $cert
    '';
  })
) my.nodesBy.hosts
