# One for each host, signed by the CA.
{ mkHostArtifact, my }:
mkHostArtifact {
  name = "server";
  outputs = {
    cert = "public";
    key = "secret";
    conf = "fs";
  };
  buildCommand = ''
    openssl ecparam -genkey -name prime256v1 -noout -out $key
    openssl req -new -key $key -subj /CN=$hostName |
      openssl x509 -req -CA ${my.artifacts.ca.cert.path} -CAkey ${my.artifacts.ca.key.path} -out $cert
    mkdir -p $conf/etc
    echo $hostName >$conf/etc/server.conf
  '';
  checkPhase = ''
    test -s $cert
  '';
}
