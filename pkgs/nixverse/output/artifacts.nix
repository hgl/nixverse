{
  lib,
  lib',
  inputs,
  userNodes,
  getUserInputs,
  getUserArtifacts,
  getHostNames,
}:
let
  inherit (userNodes) nodes;
  # The artifacts, evaluated with the flake's nixpkgs for a system.
  getArtifacts =
    system:
    getUserArtifacts {
      pkgs = inputs.nixpkgs-unstable.legacyPackages.${system};
      inputs' = getUserInputs {
        inherit system;
        channel = "unstable";
      };
      inherit (userNodes) nodes nodesBy;
    };
  # Those that are built, by the name they're kept by: the shared ones, and those
  # for each host of the others.
  getLeafArtifacts =
    artifacts:
    lib.concatMapAttrs (
      name: artifact:
      if artifact ? hosts then
        lib.mapAttrs' (_: forHost: lib.nameValuePair forHost.name forHost) artifact.hosts
      else
        lib.optionalAttrs (artifact.type == "artifact") { ${name} = artifact; }
    ) artifacts;
in
{
  # What artifacts_gc keeps, as a string of words: the name of each artifact, and
  # NAME:OUTPUT:HOST for each host using a secret output.
  getUsedArtifacts =
    system:
    toString (
      lib.attrNames (getLeafArtifacts (getArtifacts system))
      ++ lib.mapAttrsToList (
        name: outputs:
        lib.mapAttrsToList (
          output: hosts: map (hostName: "${name}:${output}:${hostName}") (lib.attrNames hosts)
        ) outputs
      ) userNodes.nodesBy.artifacts
    );
  # A makefile building the artifacts named, or in the groups named, or every
  # artifact if none is, with what they interpolate, as a string. The secret
  # outputs the hosts among the nodes named, or in the groups among them, use
  # are encrypted to them. Each recipe runs artifacts_process
  # from the CLI, which builds the store paths it's given when it needs them.
  # Only the hosts among the nodes named are looked at. The build commands are
  # evaluated with the flake's nixpkgs for `system`, the one they run on.
  mkArtifactsMakefile =
    {
      system,
      names ? [ ],
      nodeNames ? [ ],
    }:
    let
      pkgs = inputs.nixpkgs-unstable.legacyPackages.${system};
      artifacts = getArtifacts system;
      leafArtifacts = getLeafArtifacts artifacts;
      # Each group, with the names of the artifacts under it, and each artifact
      # with separate outputs for each host, with the names of those.
      artifactGroups = lib.mapAttrs (
        name: artifact: lib.attrNames (getLeafArtifacts (artifact.artifacts or { ${name} = artifact; }))
      ) (lib.filterAttrs (_: artifact: artifact.type == "artifact-group" || artifact ? hosts) artifacts);
      hostNames = getHostNames nodeNames;
      # The secret outputs each host looked at uses.
      hostSecrets = lib.genAttrs hostNames (
        hostName: lib'.getArtifactSecrets userNodes.nodesBy.hosts.${hostName}.config
      );
      isFS =
        kind:
        lib.elem kind [
          "build-fs"
          "fs"
          "private-fs"
          "secret-fs"
        ];
      # The *fs outputs each host looked at uses, as NAME/OUTPUT.
      hostFSOutputs = lib.genAttrs hostNames (
        hostName:
        let
          paths = map toString (userNodes.nodesBy.hosts.${hostName}.config.system.extraDependencies or [ ]);
          uses = lib.concatMap (
            artifact:
            map (output: "${artifact.name}/${output}") (
              lib.filter (
                output: isFS artifact.outputs.${output} && lib.elem (toString artifact.${output}) paths
              ) (lib.attrNames artifact.outputs)
            )
          ) (lib.attrValues leafArtifacts);
          hostNameOf = use: leafArtifacts.${dirOf use}.hostName;
          others = lib.filter (use: hostNameOf use != null && hostNameOf use != hostName) uses;
          other = lib.head others;
        in
        assert lib.assertMsg (others == [ ])
          "Host ${hostName} has artifact ${dirOf other} in system.extraDependencies, but it's for host ${hostNameOf other}";
        uses
      );
      # Those not kept with the host's own files, with their kinds, for
      # node_files.
      hostOtherOutputs = lib.mapAttrs (
        _: uses:
        lib.concatMap (
          use:
          let
            artifact = leafArtifacts.${dirOf use};
            kind = artifact.outputs.${baseNameOf use};
          in
          lib.optional (artifact.hostName == null || kind == "build-fs") "${use}:${kind}"
        ) uses
      ) hostFSOutputs;
      # Each output with a path, by what its path refers to in a string's
      # context: the derivation, or for a built public one, the store path of
      # its files. While building, the output's files are elsewhere, so its
      # path is never built.
      outputPaths = lib.listToAttrs (
        lib.concatMap (
          artifact:
          lib.mapAttrsToList
            (
              output: kind:
              let
                inherit (artifact.${output}) path;
              in
              lib.nameValuePair (lib.head (lib.attrNames (builtins.getContext path))) {
                inherit (artifact) name;
                inherit output kind;
                path = builtins.unsafeDiscardStringContext path;
              }
            )
            (
              lib.filterAttrs (
                _: kind:
                !(lib.elem kind [
                  "build"
                  "build-fs"
                  "secret-fs"
                ])
              ) artifact.outputs
            )
        ) (lib.attrValues leafArtifacts)
      );
      # The outputs a command interpolates, from its string context, the way a
      # derivation finds its inputs, by name rather than by store path.
      usedOutputs =
        command:
        lib.sortOn (dep: "${dep.name}:${dep.output}") (
          lib.concatMap (key: lib.optional (outputPaths ? ${key}) outputPaths.${key}) (
            lib.attrNames (builtins.getContext command)
          )
        );
      # A command as written in the makefile, with each output it interpolates
      # written as @NAME:OUTPUT@, which artifacts_run replaces with the output's
      # path.
      commandText =
        name: command:
        let
          text =
            builtins.replaceStrings (map (p: p.path) (lib.attrValues outputPaths))
              (map (p: "@${p.name}:${p.output}@") (lib.attrValues outputPaths))
              (lib.removeSuffix "\n" (builtins.unsafeDiscardStringContext command));
          # Lines make would take as ending the define holding the command, or
          # starting one inside it.
          directives = lib.filter (
            line:
            builtins.match "[[:space:]]*((export|override|private)[[:space:]]+)*(define|endef)([[:space:]].*)?" line
            != null
          ) (lib.splitString "\n" text);
        in
        assert lib.assertMsg (
          directives == [ ]
        ) "Artifact `${name}` has a command with a line make reads as a directive: ${lib.head directives}";
        text;
      # The store paths a command uses, other than the outputs', for
      # `nix build`.
      inputsOf =
        command:
        lib.concatLists (
          lib.mapAttrsToList (
            path: context:
            lib.optional (context.path or false) path
            ++ lib.optional (context.allOutputs or false) "${path}^*"
            ++ lib.optional (context ? outputs) "${path}^${lib.concatStringsSep "," context.outputs}"
          ) (lib.filterAttrs (key: _: !(outputPaths ? ${key})) (builtins.getContext command))
        );
      # Store paths written without their hashes, so that updating nixpkgs, or
      # rebuilding an output the command uses, doesn't change the command.
      normalize =
        command:
        lib.concatMapStrings (part: if lib.isList part then "/nix/store/" else part) (
          builtins.split "/nix/store/[0-9a-z]{32}-" (builtins.unsafeDiscardStringContext command)
        );
      # A shell word in a recipe, where make expands $.
      word = s: lib.replaceStrings [ "$" ] [ "$$" ] (lib.escapeShellArg s);
      words = list: word (toString list);
      depWords = deps: map (dep: "${dep.name}:${dep.output}:${dep.kind}") deps;
      rule =
        name: artifact:
        let
          deps = usedOutputs artifact.buildCommand;
          checkDeps = lib.optionals (artifact.checkPhase != null) (usedOutputs artifact.checkPhase);
          # The outputs each host looked at uses.
          hostUses = lib.concatLists (
            lib.mapAttrsToList (
              hostName: secrets:
              map (secret: {
                inherit hostName;
                inherit (secret) output;
              }) (lib.filter (secret: secret.name == name) secrets)
            ) hostSecrets
          );
          hosts = map (use: "${use.output}:${use.hostName}") hostUses;
          # The name of the host its secret-fs outputs are encrypted to, other
          # than that host's key itself.
          secretFSHostNames = lib.optional (
            artifact.hostName != null
            && lib.elem "secret-fs" (lib.attrValues artifact.outputs)
            && name != "age-key-${artifact.hostName}"
          ) artifact.hostName;
          prerequisites = lib.remove name (
            lib.unique (
              map (dep: dep.name) (deps ++ checkDeps)
              # The key of each host it's encrypted to.
              ++ map (hostName: "age-key-${hostName}") (map (use: use.hostName) hostUses ++ secretFSHostNames)
            )
          );
          # The directories of the hosts it and what it interpolates are for.
          hostDirs = lib.concatMap (
            name:
            let
              inherit (leafArtifacts.${name}) hostName;
            in
            lib.optional (hostName != null) "[${name}]=${word nodes.${hostName}.dir}"
          ) ([ name ] ++ prerequisites);
          env = pkgs.buildEnv {
            name = "artifact-env-${name}";
            paths = artifact.nativeBuildInputs;
          };
          inputs = [
            "${builtins.unsafeDiscardStringContext env.drvPath}^out"
          ]
          ++ inputsOf artifact.buildCommand
          ++ lib.optionals (artifact.checkPhase != null) (inputsOf artifact.checkPhase);
          options = [
            "--command-hash ${builtins.hashString "sha256" (normalize artifact.buildCommand)}"
            "--outputs ${words (lib.mapAttrsToList (output: kind: "${output}:${kind}") artifact.outputs)}"
            "--env ${builtins.unsafeDiscardStringContext env.outPath}"
            "--inputs ${words (lib.unique inputs)}"
          ]
          ++ lib.optional (deps != [ ]) "--deps ${words (depWords deps)}"
          ++ lib.optional (checkDeps != [ ]) "--check-deps ${words (depWords checkDeps)}"
          ++ lib.optional (artifact.hostName != null) "--host-name ${word artifact.hostName}"
          ++ lib.optional (hosts != [ ]) "--hosts ${words hosts}";
          # A command reaches the recipe through a variable make doesn't
          # expand, private so that the artifact's prerequisites don't get it.
          command = variable: kind: text: ''
            define ${name}_${kind}
            ${commandText name text}
            endef
            ${name}: private export ${variable} = $(value ${name}_${kind})
          '';
        in
        command "ARTIFACT_BUILD" "build" artifact.buildCommand
        + lib.optionalString (artifact.checkPhase != null) (
          command "ARTIFACT_CHECK" "check" artifact.checkPhase
        )
        + ''
          ${toString ([ "${name}:" ] ++ prerequisites)}
          ${"\t"}. ${../share}/utils.sh
          ${"\t"}declare -A artifact_host_dirs=(${toString hostDirs})
          ${"\t"}artifacts_process ${name} \
          ${lib.concatMapStringsSep " \\\n" (option: "\t\t${option}") options}
        '';
      unknown = lib.filter (name: !(leafArtifacts ? ${name} || artifactGroups ? ${name})) names;
      # The artifacts named, a group standing for its artifacts.
      goals =
        if names != [ ] then
          lib.unique (lib.concatMap (name: artifactGroups.${name} or [ name ]) names)
        else
          lib.attrNames (
            lib.filterAttrs (
              name: artifact:
              let
                kinds = lib.attrValues artifact.outputs;
                used =
                  lib.any (use: dirOf use == name) (lib.concatLists (lib.attrValues hostFSOutputs))
                  || lib.any (secret: secret.name == name) (lib.concatLists (lib.attrValues hostSecrets));
              in
              used
              # The files of one for a host are put among the host's own, which are
              # all copied to it.
              ||
                !(artifact.hostName != null && lib.any isFS kinds)
                && (nodeNames == [ ] || lib.any (kind: !isFS kind) kinds)
            ) leafArtifacts
          );
    in
    assert lib.assertMsg (unknown == [ ]) "Unknown artifact or group of artifacts ${lib.head unknown}";
    ''
      SHELL := bash
      .SHELLFLAGS := -euo pipefail -c
      .ONESHELL:
      .SILENT:
      # Make reads it, and warns that it's undefined without the builtin variables.
      GNUMAKEFLAGS :=

      .PHONY: all ${toString (lib.attrNames leafArtifacts)}
      # Stage what was built once they're done, rather than from each recipe,
      # which would contend for git's index lock.
      all: ${toString goals}
      ${"\t"}. ${../share}/utils.sh
      ${"\t"}artifacts_stage
      ${lib.concatMapStrings (
        hostName:
        "\tnode_files ${hostName} ${word nodes.${hostName}.dir} ${words hostOtherOutputs.${hostName}}\n"
      ) hostNames}
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList rule leafArtifacts)}'';
}
