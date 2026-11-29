{
  lib',
  ...
}:
let
  publicDir = toString ./dirAttrs/public;
  privateDir = toString ./dirAttrs/private;
in
{
  genImportPathAttrsByNames = {
    expr =
      lib'.genImportPathAttrsByNames
        [ "a" "b" "public" ]
        [
          publicDir
          privateDir
        ];
    expected = {
      a = [
        "${publicDir}/a.nix"
        "${privateDir}/a/default.nix"
      ];
      b = [
        "${publicDir}/b/default.nix"
        "${privateDir}/b.nix"
      ];
      public = [
        "${publicDir}/public.nix"
      ];
    };
  };
  genImportPathAttrsByNamesEmpty = {
    expr =
      lib'.genImportPathAttrsByNames
        [ "non-exist" ]
        [
          publicDir
        ];
    expected = {
      non-exist = [ ];
    };
  };
  genSubdirImportPathAttrsByNames = {
    expr =
      lib'.genSubdirImportPathAttrsByNames
        [ "home" ]
        [
          publicDir
          privateDir
        ];
    expected = {
      subdir = [
        "${publicDir}/subdir/home/default.nix"
        "${privateDir}/subdir/home.nix"
      ];
    };
  };
  genImportPathAttrs = {
    expr = lib'.genImportPathAttrs [
      publicDir
      privateDir
    ];
    expected = {
      a = [
        "${publicDir}/a.nix"
        "${privateDir}/a/default.nix"
      ];
      b = [
        "${publicDir}/b/default.nix"
        "${privateDir}/b.nix"
      ];
      public = [
        "${publicDir}/public.nix"
      ];
      private = [
        "${privateDir}/private/default.nix"
      ];
    };
  };
  genImportPathAttrsDup =
    let
      dir = toString ./dupDirAttrs;
    in
    {
      expr = lib'.genImportPathAttrs [
        dir
      ];
      expectedError = {
        type = "ThrownError";
        msg = "Both ${dir}/a/default.nix and ${dir}/a.nix exist, only one is allowed";
      };
    };
}
