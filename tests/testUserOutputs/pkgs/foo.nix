{ my, stdenv }:
assert my.inputs'.sample.packages.pkg == "pkg-${stdenv.hostPlatform.system}";
"foo-${stdenv.hostPlatform.system}"
