# Only for using locally, so no host can use it.
{ mkArtifact }:
mkArtifact {
  name = "local";
  outputs.file = "build";
  buildCommand = "echo local >$file";
}
