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
#                           a build output, a file or a directory, or a build-fs one,
#                           a directory, never committed
#
# An artifact is either shared, with the same outputs for every host using it
# (mkArtifact), or has separate ones for each host (mkHostArtifact). The latter's
# are kept like those of an artifact <name>-<host>. Fs, private-fs and secret-fs
# outputs are like public, private and secret ones, but directories laid out like
# a host's root file system. A shared one's are in outputs too, and those for one
# host are among the host's own files:
#
#   <host's directory>/secrets/fs/<path>
#                           the files of a secret-fs output, committed encrypted
#                           to the host's age key, or if it's that key, to the
#                           master keys
#   <host's directory>/fs/<path>
#                           the files of an fs or private-fs output, committed
#                           as they are, the latter's in private
#
# An artifact with nothing committed has its artifact.json in build too.
#
# If the flake has a private directory, all of it but the public outputs and
# what's in build is in there instead, like `private/artifacts/results`.
# `results` can't be the name of an artifact or a group.
#
# Returns each artifact and each group by name, in one namespace, which is
# `my.artifacts`:
#
#   <name>.<output>.path        where the output is, for a public or private one,
#                               and for a secret one in another artifact's
#                               commands; an fs or private-fs one's is a directory
#                               laid out like the root file system, with only
#                               its files
#   <name>.hosts.<host>         for one with separate outputs for each host, those
#                               for another host than the one whose configuration
#                               it's used in, which it otherwise has. Outside a
#                               host's configuration, like in another artifact,
#                               it only has these.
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
# host gets the path from the sops-nix secret it defines. A build output has
# nothing: it's for using locally, and may not be there, so no configuration
# or other artifact can refer to it.
#
# Nixverse defines some itself, in ./artifacts: the keys of each NixOS host.
#
# The files of build-fs, fs, private-fs and secret-fs outputs are copied to a host's
# root file system when installing or deploying it, if it's a NixOS host with the
# output in system.extraDependencies, like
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
  # The name of the host whose configuration gets the artifacts, if any, which has
  # its own file for each secret output.
  currentHostName ? null,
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
  # hostName is the host the artifact is for, or null if it's shared.
  mkOutput =
    name: hostName: output:
    let
      resultFiles = results: {
        path =
          let
            path = "${results}/${name}/outputs/${output}";
            storeName = "artifact-${name}-${output}";
          in
          if lib.pathExists path then committed path storeName else "${notBuilt name storeName}";
      };
      # Of one whose files are copied to a host's root file system.
      rootFiles = {
        # What system.extraDependencies has of it. It's the same whichever pkgs
        # the artifact is called with, which is how a host's are recognized.
        outPath = "${builtins.toFile "artifact-${name}-${output}" ''
          The files of the output ${output} of artifact ${name} are copied to the root file system of the nodes with it in system.extraDependencies.
        ''}";
        path = throw "The output ${output} of artifact ${name} has no path, since its files are copied to a node's root file system. Add it to the node's system.extraDependencies instead";
      };
      # Of one whose files are among the host's own in PREFIX, the flake or its
      # private directory.
      hostFiles =
        prefix:
        rootFiles
        // {
          path =
            let
              record = "${privateResults}/${name}/artifact.json";
              dir = "${prefix}${nodesBy.hosts.${hostName}.dir}/fs";
              files = lib.optionals (lib.pathExists record) (
                map (file: lib.removePrefix "${dir}/" file) ((lib.importJSON record).files.${output} or [ ])
              );
              storeName = "artifact-${name}-${output}-files";
            in
            if files != [ ] && lib.all (file: lib.pathExists "${userFlakePath}/${dir}/${file}") files then
              builtins.path {
                path = "${userFlakePath}/${dir}";
                name = storeName;
                # The host's other files are there too.
                filter =
                  path: type:
                  let
                    file = lib.removePrefix "${userFlakePath}/${dir}/" path;
                  in
                  if type == "directory" then
                    lib.any (other: lib.hasPrefix "${file}/" other) files
                  else
                    lib.elem file files;
              }
            else
              "${notBuilt name storeName}";
        };
    in
    {
      build-fs = rootFiles;
      fs = if hostName == null then rootFiles // resultFiles publicResults else hostFiles "";
      private-fs =
        if hostName == null then
          rootFiles // resultFiles privateResults
        else
          hostFiles (lib.optionalString hasPrivate "private/");
      secret-fs = rootFiles;
      public = resultFiles publicResults;
      private = resultFiles privateResults;
      secret = {
        path = "${pkgs.runCommandLocal "artifact-${name}-${output}" { } ''
          echo >&2 "The output ${output} of artifact ${name} is secret, so only another artifact can use its path. A host can define a sops-nix secret with its sopsSecret and use that secret's path"
          exit 1
        ''}";
      }
      // lib.optionalAttrs (currentHostName != null) {
        sopsSecret =
          let
            path = "${privateResults}/${name}/hosts/${currentHostName}/${output}";
            storeName = "artifact-secret-${name}-${output}";
            built = lib.pathExists path;
          in
          assert lib.assertMsg (hostName == null || hostName == currentHostName)
            "Host ${currentHostName} can't have the secret output ${output} of artifact ${name}, which is for host ${hostName}";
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
  mkArtifactFor =
    # Whether it's defined in the flake's private directory.
    isPrivate:
    # The name of the host it's for, or null if it's shared.
    hostName:
    {
      name,
      # The outputs the build command creates, each at the path it gets as an
      # environment variable of the same name, and the kind each is:
      # - public: a file or a directory, committed as it is
      # - private: the same, but in the flake's private directory, if it has one
      # - secret: a file, since that's what a sops-nix secret is, committed
      #   encrypted
      # - build: a file or a directory for using locally, never committed
      # - build-fs, fs, private-fs, secret-fs: a directory with files to copy to
      #   the root file system of the hosts using it, committed the way a build,
      #   public, private or secret one is
      outputs ? {
        out = if isPrivate then "private" else "public";
      },
      buildCommand,
      # Whether the stored outputs are still valid, run with the same
      # environment as buildCommand. If it fails, the artifact is stale.
      checkPhase ? null,
      nativeBuildInputs ? [ ],
    }@args:
    let
      name = args.name + lib.optionalString (hostName != null) "-${hostName}";
    in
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
        "build"
        "build-fs"
        "fs"
        "private-fs"
        "secret-fs"
      ];
      unknownKind = lib.filter (output: !(lib.elem outputs.${output} kinds)) (lib.attrNames outputs);
      ofKind = kind: lib.attrNames (lib.filterAttrs (_: k: k == kind) outputs);
      publics = ofKind "public" ++ ofKind "fs";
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
          hostName
          buildCommand
          checkPhase
          nativeBuildInputs
          ;
      };
      reserved = lib.filter (
        output:
        artifact ? ${output}
        || lib.elem output [
          "hosts"
          "path"
          "outPath"
          "sopsSecret"
        ]
      ) (lib.attrNames outputs);
      byOutput = lib.mapAttrs (output: kind: (mkOutput name hostName output).${kind}) (
        lib.filterAttrs (_: kind: kind != "build") outputs
      );
    in
    assert lib.assertMsg (invalid == [ ])
      "Artifact `${name}` has an output named `${lib.head invalid}`, a name must start with a lowercase letter and may only contain letters, digits and `_`";
    assert lib.assertMsg (reserved == [ ])
      "Artifact `${name}` can't have an output named `${lib.head reserved}`, which artifacts already have";
    assert lib.assertMsg (unknownKind == [ ])
      "The output `${lib.head unknownKind}` of artifact `${name}` can only be ${lib.concatStringsSep ", " kinds}";
    assert lib.assertMsg (!isPrivate || publics == [ ])
      "The output `${lib.head publics}` of artifact `${name}` can't be ${outputs.${lib.head publics}}, since the artifact is defined in the private directory, make it ${
        if outputs.${lib.head publics} == "fs" then "private-fs" else "private"
      }";
    artifact // byOutput // byOutput.out or { };
  mkArtifact = isPrivate: args: mkArtifactFor isPrivate null args;
  # Returns an artifact with separate outputs for each host, given what mkArtifact
  # takes. Its commands get the host's name as the environment variable hostName.
  # In a host's configuration, it's the one for that host.
  mkHostArtifact =
    isPrivate: args:
    let
      hosts = lib.mapAttrs (hostName: _: mkArtifactFor isPrivate hostName args) nodesBy.hosts;
      noHost =
        lib.genAttrs
          (
            lib.attrNames (args.outputs or { out = null; })
            ++ [
              "path"
              "outPath"
              "sopsSecret"
            ]
          )
          (
            _:
            throw "Artifact ${args.name} has separate outputs for each host, use those of one: my.artifacts.${args.name}.hosts.<host>"
          );
    in
    (if currentHostName == null then noHost else hosts.${currentHostName})
    // {
      type = "artifact";
      inherit (args) name;
      inherit hosts;
    };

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
      isPrivate = lib.hasPrefix "${userFlakePath}/private/" (toString path);
    in
    f (
      builtins.intersectAttrs (lib.functionArgs f) (
        scope
        // {
          mkArtifact = args: mkArtifact isPrivate args;
          mkHostArtifact = args: mkHostArtifact isPrivate args;
        }
      )
    );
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
  byPlace = [
    (scan ./artifacts [ ])
  ]
  ++ map (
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
  # Where each name is defined, those a host artifact's outputs are kept by
  # included.
  byName = lib.groupBy (entry: entry.name) (
    lib.concatMap (
      file:
      lib.concatMap (
        artifact:
        map (name: {
          inherit (file) path;
          inherit name artifact;
        }) ([ artifact.name ] ++ lib.mapAttrsToList (_: forHost: forHost.name) (artifact.hosts or { }))
      ) file.artifacts
    ) (lib.attrValues files)
  );
  # Each artifact, by name.
  leafArtifacts = lib.concatMapAttrs (
    name: defined:
    let
      first = lib.head defined;
      second = lib.elemAt defined 1;
    in
    assert lib.assertMsg (
      lib.length defined == 1
    ) "Artifact `${name}` is defined in both `${relative first.path}` and `${relative second.path}`";
    lib.optionalAttrs (first.artifact.name == name) { ${name} = first.artifact; }
  ) byName;
  # Each group's directory, by its name, which has to be unique among them,
  # and among the artifacts' names.
  groupDirs =
    let
      dirs = lib.unique (lib.concatMap (file: file.groups) (lib.attrValues files));
      dirsByName = lib.groupBy baseNameOf dirs;
      sameName = lib.filterAttrs (_: dirs: lib.length dirs > 1) dirsByName;
      sameNameGroup = lib.head (lib.attrNames sameName);
      collisions = lib.filter (groupName: byName ? ${groupName}) (lib.attrNames dirsByName);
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
