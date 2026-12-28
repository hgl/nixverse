# The artifacts in `artifacts` directories, the flake's and the bundles':
# files that are built once and then kept, like keys and certificates, rather
# than rebuilt whenever they're needed. Each file there defines one artifact
# or a set of them, and the directories they're in are groups, named by the
# directories' names, which `nixverse artifacts build` can build together. An
# artifact is written the way a package is (see mkArtifact), but its outputs
# are state: they can be secret, they can be random, and some need the
# network. So they're kept in the repository, not in the store, in the
# flake's `artifacts/results` directory:
#
#   artifacts/results/<name>/
#     artifact.json         what the outputs were built from
#     outputs/<output>      a public or private output, a file or a directory,
#                           committed in plaintext, or a secret one, a file,
#                           committed encrypted to the sops config's master keys
#     hosts/<host>/<output> a secret output, encrypted to only the host, for
#                           each host using it, so that none can tell which
#                           others do
#   build/artifacts/results/<name>/<output>
#                           a local output, a file or a directory, or an fs one,
#                           a directory, never committed
#
# An artifact with only local and fs outputs has its artifact.json there too.
#
# If the flake has a private directory, all of it but the public outputs is in
# `private/artifacts/results` instead. `results` can't be the name of an artifact
# or a group.
#
# Returns each artifact and each group by name, in one namespace, which is
# `my.artifacts`:
#
#   <name>.<output>.path        where the output is, for a public or private one,
#                               and for a secret one in another artifact's
#                               commands
#   <name>.<output>.sopsSecret  for a secret one, the sops-nix secret a host
#                               gets it with:
#                               `sops.secrets.foo = my.artifacts.foo.key.sopsSecret;`
#   <name>.path                 those of the output named out, if it has one,
#   <name>.sopsSecret           like a package stands for its out
#   <name>.children             a group's artifacts and groups, like a group
#   <name>.descendants          node's, and its artifacts at any depth, with
#   <name>.artifacts            and without the groups
#
# and for an artifact, what mkArtifact was given: outputs, buildCommand,
# checkPhase and nativeBuildInputs.
#
# A public or private output's path is the committed one, copied into the store on its
# own. A secret output's is only a name for it, since the store can't have it:
# a build command's string context tells which outputs it uses, and `nixverse
# artifacts build` puts the files there instead (see mkArtifactsMakefile). A
# host gets the path from the sops-nix secret it defines. A local output has
# nothing: it's for using locally, and may not be there, so no configuration
# or other artifact can refer to it.
#
# An fs output is laid out like a host's root file system. Its files are copied
# there when installing or deploying a NixOS host that has it in
# system.extraDependencies, like
# `system.extraDependencies = [ my.artifacts.foo ];` for the output named out.
{
  lib,
  userFlakePath,
  userBundleNames,
  userLib,
  getUserPkgs,
}:
# The artifact files are called with pkgs and inputs', and get nodes and
# nodesBy as theirs.
{
  pkgs,
  inputs',
  nodes,
  nodesBy,
  # The host whose configuration gets the artifacts, if any, which has its own
  # file for each secret output.
  hostName ? null,
}:
let
  # An output that hasn't been built yet still evaluates, but its store path
  # fails to build.
  notBuilt =
    name: storeName:
    pkgs.runCommandLocal storeName { } ''
      echo >&2 "Artifact ${name} hasn't been built yet, run: nixverse artifacts build ${name}"
      exit 1
    '';
  # The committed file or directory, copied into the store on its own, so that
  # what uses it doesn't refer to the flake's whole source.
  committed =
    path: storeName:
    builtins.path {
      inherit path;
      name = storeName;
    };
  hasPrivate = lib.pathExists "${userFlakePath}/private";
  publicResults = "${userFlakePath}/artifacts/results";
  # Those of the outputs that aren't public.
  privateResults = "${userFlakePath}/${lib.optionalString hasPrivate "private/"}artifacts/results";

  # What refers to an output of each kind. The store paths are named after the
  # artifact and the output, so no two outputs share one.
  mkOutput =
    name: output:
    let
      committedOutput = results: {
        path =
          let
            path = "${results}/${name}/outputs/${output}";
            storeName = "artifact-${name}-${output}";
          in
          if lib.pathExists path then committed path storeName else "${notBuilt name storeName}";
      };
    in
    {
      fs = {
        # What system.extraDependencies has of it. It's the same whichever pkgs
        # the artifact is called with, which is how a host's are recognized.
        outPath = "${builtins.toFile "artifact-${name}-${output}" ''
          The files of the output ${output} of artifact ${name} are copied to the root file system of the nodes with it in system.extraDependencies.
        ''}";
        path = throw "The output ${output} of artifact ${name} has no path, since its files are copied to a node's root file system. Add it to the node's system.extraDependencies instead";
      };
      public = committedOutput publicResults;
      private = committedOutput privateResults;
      secret = {
        path = "${pkgs.runCommandLocal "artifact-${name}-${output}" { } ''
          echo >&2 "The output ${output} of artifact ${name} is secret, so only another artifact can use its path. A host can define a sops-nix secret with my.artifacts.${name}.${output}.sopsSecret and use that secret's path"
          exit 1
        ''}";
      }
      // lib.optionalAttrs (hostName != null) {
        sopsSecret =
          let
            path = "${privateResults}/${name}/hosts/${hostName}/${output}";
            storeName = "artifact-secret-${name}-${output}";
            built = lib.pathExists path;
          in
          {
            # sops-nix reads the file while evaluating, so one that hasn't been
            # built yet is a file too, rather than something to build, and
            # host.nix fails instead.
            sopsFile = if built then committed path storeName else builtins.toFile storeName "";
            format = "binary";
            # How a host's secrets tell which outputs it uses, an option host.nix
            # adds to sops-nix's.
            artifact = {
              inherit name output built;
            };
          };
      };
    };

  # Returns the artifact as `my.artifacts` has it, the way mkDerivation returns
  # the package itself: nothing is built, but where its outputs are is known.
  mkArtifact =
    # Whether it's defined in the flake's private directory.
    isPrivate:
    {
      name,
      # The outputs the build command creates, each at the path it gets as an
      # environment variable of the same name, and the kind each is:
      # - public: a file or a directory, committed as it is
      # - private: the same, but in the flake's private directory
      # - secret: a file, since that's what a sops-nix secret is, committed
      #   encrypted
      # - local: a file or a directory for using locally, never committed
      # - fs: a directory with files to copy to the root file system of the hosts
      #   using it, never committed
      outputs ? {
        out = if isPrivate then "private" else "public";
      },
      buildCommand,
      # Whether the stored outputs are still valid, run with the same
      # environment as buildCommand. If it fails, the artifact is stale.
      checkPhase ? null,
      nativeBuildInputs ? [ ],
    }:
    assert lib.assertMsg (
      lib.match "[a-zA-Z0-9_][a-zA-Z0-9_.-]*" name != null
    ) "Artifact name `${name}` may only contain letters, digits, `_`, `.` and `-`";
    assert lib.assertMsg (
      name != "results"
    ) "`results` is where the artifacts' outputs are kept, it can't be an artifact's name";
    assert lib.assertMsg (lib.isAttrs outputs && outputs != { })
      "Artifact `${name}` must have an attribute set of outputs, like { cert = \"public\"; key = \"secret\"; }";
    let
      kinds = [
        "public"
        "private"
        "secret"
        "local"
        "fs"
      ];
      unknownKind = lib.filter (output: !(lib.elem outputs.${output} kinds)) (lib.attrNames outputs);
      ofKind = kind: lib.attrNames (lib.filterAttrs (_: k: k == kind) outputs);
      # Not starting with an uppercase letter also keeps them from replacing
      # the environment variables programs read, like PATH.
      invalid = lib.filter (output: lib.match "[a-z][a-zA-Z0-9_]*" output == null) (
        lib.attrNames outputs
      );
      artifact = {
        type = "artifact";
        inherit
          name
          outputs
          buildCommand
          checkPhase
          nativeBuildInputs
          ;
      };
      reserved = lib.filter (
        output:
        artifact ? ${output}
        || lib.elem output [
          "path"
          "outPath"
          "sopsSecret"
        ]
      ) (lib.attrNames outputs);
      byOutput = lib.mapAttrs (output: kind: (mkOutput name output).${kind}) (
        lib.filterAttrs (_: kind: kind != "local") outputs
      );
    in
    assert lib.assertMsg (invalid == [ ])
      "Artifact `${name}` has an output named `${lib.head invalid}`, a name must start with a lowercase letter and may only contain letters, digits and `_`";
    assert lib.assertMsg (reserved == [ ])
      "Artifact `${name}` can't have an output named `${lib.head reserved}`, which artifacts already have";
    assert lib.assertMsg (unknownKind == [ ])
      "The output `${lib.head unknownKind}` of artifact `${name}` can only be ${lib.concatStringsSep ", " kinds}";
    assert lib.assertMsg (!isPrivate || ofKind "public" == [ ])
      "The output `${lib.head (ofKind "public")}` of artifact `${name}` can't be public, since the artifact is defined in the private directory, make it private";
    assert lib.assertMsg (hasPrivate || ofKind "private" == [ ])
      "The output `${lib.head (ofKind "private")}` of artifact `${name}` can't be private, since the flake has no private directory";
    artifact // byOutput // byOutput.out or { };

  scope = pkgs // {
    my = {
      lib = userLib;
      inherit inputs' nodes nodesBy;
      pkgs = getUserPkgs { inherit inputs' pkgs; };
      inherit artifacts;
    };
  };
  # Like callPackage, but without making the result overridable. An overridden
  # artifact would share its results directory with the original, and never be
  # built, and a set of artifacts would get attributes that aren't artifacts.
  call =
    path:
    let
      f = import path;
      isPrivate = lib.hasPrefix "private/" (relative path);
    in
    f (builtins.intersectAttrs (lib.functionArgs f) (scope // { mkArtifact = mkArtifact isPrivate; }));
  relative = path: lib.removePrefix "${userFlakePath}/" path;

  # The artifact files under a directory, by their path relative to it without
  # `.nix`. A subdirectory is a group of artifacts, unless it has a
  # default.nix, which makes it a file, like a package's directory.
  scan =
    dir: prefix:
    lib.optionalAttrs (lib.pathExists dir) (
      lib.concatMapAttrs (
        entry: type:
        let
          path = "${dir}/${entry}";
          key = name: lib.concatStringsSep "/" (prefix ++ [ name ]);
        in
        if type == "regular" && lib.hasSuffix ".nix" entry then
          { ${key (lib.removeSuffix ".nix" entry)} = path; }
        else if type == "directory" && lib.pathExists "${path}/default.nix" then
          { ${key entry} = "${path}/default.nix"; }
        # Where the outputs are kept.
        else if type == "directory" && prefix == [ ] && entry == "results" then
          { }
        else if type == "directory" then
          scan path (prefix ++ [ entry ])
        else
          { }
      ) (builtins.readDir dir)
    );
  # The flake's and every bundle's `artifacts` directories. As with packages,
  # a file in the flake's private directory replaces the one at the same path,
  # and the flake and the bundles share one namespace.
  places = [ "" ] ++ map (bundleName: "bundles/${bundleName}/") userBundleNames;
  byPlace = map (
    place:
    scan "${userFlakePath}/${place}artifacts" [ ]
    // scan "${userFlakePath}/private/${place}artifacts" [ ]
  ) places;
  filePaths =
    let
      zipped = lib.zipAttrs byPlace;
      collisions = lib.filterAttrs (_: paths: lib.length paths > 1) zipped;
      collision = lib.head (lib.attrNames collisions);
    in
    assert lib.assertMsg (collisions == { })
      "Artifact file `${collision}` exists in both `${
        relative (lib.elemAt collisions.${collision} 0)
      }` and `${relative (lib.elemAt collisions.${collision} 1)}`";
    lib.mapAttrs (_: lib.head) zipped;

  # A file returns one artifact or a set of them.
  files = lib.mapAttrs (
    key: path:
    let
      value = call path;
      artifacts = if value.type or null == "artifact" then [ value ] else lib.attrValues value;
    in
    assert lib.assertMsg (lib.isAttrs value)
      "`${relative path}` must return an artifact or an attribute set of artifacts";
    {
      inherit path;
      # The groups it's in: each directory it's under.
      groups =
        let
          dirs = lib.init (lib.splitString "/" key);
        in
        lib.genList (n: lib.concatStringsSep "/" (lib.take (n + 1) dirs)) (lib.length dirs);
      artifacts = map (
        artifact:
        assert lib.assertMsg (
          artifact.type or null == "artifact"
        ) "`${relative path}` must return an artifact or an attribute set of artifacts";
        artifact
      ) artifacts;
    }
  ) filePaths;
  byName = lib.groupBy (entry: entry.artifact.name) (
    lib.concatMap (
      file:
      map (artifact: {
        inherit (file) path;
        inherit artifact;
      }) file.artifacts
    ) (lib.attrValues files)
  );
  # Each artifact, by name.
  leafArtifacts = lib.mapAttrs (
    name: defined:
    let
      first = lib.head defined;
      second = lib.elemAt defined 1;
    in
    assert lib.assertMsg (
      lib.length defined == 1
    ) "Artifact `${name}` is defined in both `${relative first.path}` and `${relative second.path}`";
    first.artifact
  ) byName;
  # Each group's directory, by its name, which has to be unique among them,
  # and among the artifacts' names.
  groupDirs =
    let
      dirs = lib.unique (lib.concatMap (file: file.groups) (lib.attrValues files));
      dirsByName = lib.groupBy baseNameOf dirs;
      sameName = lib.filterAttrs (_: dirs: lib.length dirs > 1) dirsByName;
      sameNameGroup = lib.head (lib.attrNames sameName);
      collisions = lib.filter (group: leafArtifacts ? ${group}) (lib.attrNames dirsByName);
      collision = lib.head collisions;
    in
    assert lib.assertMsg (!dirsByName ? results)
      "`${lib.head dirsByName.results}` is an artifact directory named `results`, which is where the artifacts' outputs are kept";
    assert lib.assertMsg (sameName == { })
      "The artifact directories `${lib.elemAt sameName.${sameNameGroup} 0}` and `${
        lib.elemAt sameName.${sameNameGroup} 1
      }` have the same name, which has to be unique";
    assert lib.assertMsg (collisions == [ ])
      "`${collision}` is both the name of an artifact directory and an artifact defined in `${
        relative (lib.head byName.${collision}).path
      }`";
    lib.mapAttrs (_: lib.head) dirsByName;
  # Each group, by name.
  artifactGroups = lib.mapAttrs (
    name: dir:
    let
      # Its direct artifacts and groups.
      childNames =
        lib.concatMap (
          file:
          lib.optionals (file.groups != [ ] && lib.last file.groups == dir) (map (a: a.name) file.artifacts)
        ) (lib.attrValues files)
        ++ lib.attrNames (lib.filterAttrs (_: subdir: dirOf subdir == dir) groupDirs);
      children = lib.genAttrs childNames (child: leafArtifacts.${child} or artifactGroups.${child});
      descendants = children // lib.concatMapAttrs (_: child: child.descendants or { }) children;
      artifacts = lib.filterAttrs (child: _: leafArtifacts ? ${child}) descendants;
    in
    {
      inherit
        name
        children
        descendants
        artifacts
        ;
      type = "artifact-group";
    }
  ) groupDirs;
  artifacts = leafArtifacts // artifactGroups;
in
artifacts
