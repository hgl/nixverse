{ mkArtifact, openssl }:
mkArtifact {
  name = "ca";
  outputs = {
    cert = "public";
    key = "secret";
  };
  nativeBuildInputs = [ openssl ];
  buildCommand = ''
    openssl ecparam -genkey -name prime256v1 -noout -out $key
    openssl req -x509 -key $key -subj /CN=CA -out $cert
  '';
}
