{
  lib,
  lib',
}:
{
  /**
    A list with `path` if it exists, otherwise an empty list.

    # Inputs

    `path`

    : The path to check

    # Type

    ```
    optionalPath :: (Path | String) -> [Path | String]
    ```

    # Examples
    :::{.example}
    ## `lib'.optionalPath` usage example

    ```nix
    optionalPath ./flake.nix
    => [ ./flake.nix ]
    optionalPath ./missing.nix
    => [ ]
    ```

    :::
  */
  optionalPath = path: lib.optional (lib.pathExists path) path;
  /**
    The file `import "${dir}/${name}"` would read, as a list: `<name>/default.nix`
    or `<name>.nix` in `dir`, or an empty list if neither exists.

    Throws if both exist.

    # Inputs

    `dir`

    : The directory to look in

    `name`

    : The name of the file or directory, without `.nix`

    # Type

    ```
    optionalImportPath :: String -> String -> [String]
    ```

    # Examples
    :::{.example}
    ## `lib'.optionalImportPath` usage example

    ```nix
    # with /flake/nodes/hgl/configuration.nix
    optionalImportPath "/flake/nodes/hgl" "configuration"
    => [ "/flake/nodes/hgl/configuration.nix" ]
    optionalImportPath "/flake/nodes/hgl" "disk-config"
    => [ ]
    ```

    :::
  */
  optionalImportPath =
    dir: name:
    let
      paths = lib'.optionalPath "${dir}/${name}/default.nix" ++ lib'.optionalPath "${dir}/${name}.nix";
      n = lib.length paths;
      path = lib.head paths;
    in
    assert lib.assertMsg (n <= 1) "Both ${path} and ${lib.elemAt paths 1} exist, only one is allowed";
    lib.optional (n != 0) path;
  /**
    For each of `names`, its import paths in all of `dirs`, in the order of
    `dirs`, as `optionalImportPath` finds them.

    Every name is in the result, with an empty list if no directory has it.

    # Inputs

    `names`

    : The names to look for, without `.nix`

    `dirs`

    : The directories to look in

    # Type

    ```
    genImportPathAttrsByNames :: [String] -> [String] -> { ${name} :: [String] }
    ```

    # Examples
    :::{.example}
    ## `lib'.genImportPathAttrsByNames` usage example

    ```nix
    # with /flake/nodes/hgl/configuration.nix and /flake/private/nodes/hgl/configuration/default.nix
    genImportPathAttrsByNames [ "configuration" "disk-config" ] [ "/flake/nodes/hgl" "/flake/private/nodes/hgl" ]
    => {
      configuration = [
        "/flake/nodes/hgl/configuration.nix"
        "/flake/private/nodes/hgl/configuration/default.nix"
      ];
      disk-config = [ ];
    }
    ```

    :::
  */
  genImportPathAttrsByNames =
    names: dirs:
    lib.zipAttrsWith (name: paths: lib.concatLists paths) (
      lib.concatMap (
        dir:
        map (name: {
          ${name} = lib'.optionalImportPath dir name;
        }) names
      ) dirs
    );
  /**
    For each subdirectory of `dirs`, the import paths of `names` inside it, as
    `optionalImportPath` finds them, by the subdirectory's name.

    Subdirectories with the same name in several of `dirs` share one list, in
    the order of `dirs`. Subdirectories with none of `names` are left out, and
    so are directories in `dirs` that don't exist.

    # Inputs

    `names`

    : The names to look for in each subdirectory, without `.nix`

    `dirs`

    : The directories whose subdirectories to look in

    # Type

    ```
    genSubdirImportPathAttrsByNames :: [String] -> [String] -> { ${subdir} :: [String] }
    ```

    # Examples
    :::{.example}
    ## `lib'.genSubdirImportPathAttrsByNames` usage example

    ```nix
    # with /flake/nodes/hgl/users/alice/home.nix and /flake/private/nodes/hgl/users/alice/home.nix
    genSubdirImportPathAttrsByNames [ "home" ] [ "/flake/nodes/hgl/users" "/flake/private/nodes/hgl/users" ]
    => {
      alice = [
        "/flake/nodes/hgl/users/alice/home.nix"
        "/flake/private/nodes/hgl/users/alice/home.nix"
      ];
    }
    ```

    :::
  */
  genSubdirImportPathAttrsByNames =
    names: dirs:
    lib.zipAttrs (
      lib.concatMap (
        dir:
        lib.optionals (lib.pathExists dir) (
          lib.concatAttrValues (
            lib.mapAttrs (
              subdir: type:
              lib.concatMap (
                name:
                let
                  paths = lib'.optionalImportPath "${dir}/${subdir}" name;
                in
                lib.optional (paths != [ ]) {
                  ${subdir} = lib.head paths;
                }
              ) names
            ) (builtins.readDir dir)
          )
        )
      ) dirs
    );
  /**
    Every import path in `dirs`, by name: each `<name>.nix` file, and each
    `<name>` directory with a `default.nix`, in the order of `dirs`.

    Directories in `dirs` that don't exist are skipped. Throws if a directory
    has both `<name>.nix` and `<name>/default.nix`.

    # Inputs

    `dirs`

    : The directories to look in

    # Type

    ```
    genImportPathAttrs :: [String] -> { ${name} :: [String] }
    ```

    # Examples
    :::{.example}
    ## `lib'.genImportPathAttrs` usage example

    ```nix
    # with /flake/pkgs/foo.nix, /flake/pkgs/bar/default.nix and /flake/private/pkgs/foo.nix
    genImportPathAttrs [ "/flake/pkgs" "/flake/private/pkgs" ]
    => {
      bar = [ "/flake/pkgs/bar/default.nix" ];
      foo = [ "/flake/pkgs/foo.nix" "/flake/private/pkgs/foo.nix" ];
    }
    ```

    :::
  */
  genImportPathAttrs =
    dirs:
    lib.zipAttrs (
      lib.concatMap (
        dir:
        lib.optional (lib.pathExists dir) (
          let
            attrs = lib.zipAttrs (
              lib.concatAttrValues (
                lib.mapAttrs (
                  name: type:
                  let
                    basename = lib.removeSuffix ".nix" name;
                    defaultPath = "${dir}/${name}/default.nix";
                  in
                  if basename != name then
                    [
                      {
                        ${basename} = "${dir}/${name}";
                      }
                    ]
                  else if lib.pathExists defaultPath then
                    [
                      {
                        ${name} = defaultPath;
                      }
                    ]
                  else
                    [ ]
                ) (builtins.readDir dir)
              )
            );
          in
          lib.mapAttrs (
            name: paths:
            let
              path = lib.head paths;
            in
            assert lib.assertMsg (
              lib.length paths == 1
            ) "Both ${path} and ${lib.elemAt paths 1} exist, only one is allowed";
            path
          ) attrs
        )
      ) dirs
    );

  /**
    Applies a function returning an attribute set to each module a module
    graph imports, like the `graph` of a configuration, and merges the
    results, like `lib.concatMapAttrs`. Disabled modules and their imports
    are left out.

    # Type

    ```
    concatMapModuleGraphToAttrs :: (Module -> AttrSet) -> [Module] -> AttrSet
    ```
  */
  concatMapModuleGraphToAttrs =
    f: graph:
    let
      # Merged at once rather than one after another, which would copy the
      # growing set for each of a system's thousands of modules.
      results =
        modules:
        lib.concatMap (
          module: lib.optionals (!module.disabled) ([ (f module) ] ++ results module.imports)
        ) modules;
    in
    lib.mergeAttrsList (results graph);

  /**
    Returns the secret outputs of artifacts a host's configuration defines
    sops-nix secrets with, whatever it names them (see getUserArtifacts), and
    whether each has been built.

    # Type

    ```
    getArtifactSecrets :: AttrSet -> [{ name :: String; output :: String; built :: Bool; }]
    ```
  */
  getArtifactSecrets =
    config:
    lib.unique (
      lib.filter (artifact: artifact != null) (
        map (secret: secret.artifact or null) (lib.attrValues (config.sops.secrets or { }))
      )
    );
}
