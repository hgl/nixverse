# Its out is private unless it says otherwise, since it's defined here.
{ mkArtifact }:
mkArtifact {
  name = "note";
  buildCommand = "echo note >$out";
}
