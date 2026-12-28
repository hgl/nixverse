{
  lib,
  lib',
  userFlake,
  ...
}:
let
  outputs = lib'.load {
    inputs = userFlake.inputs // {
      self = userFlake;
    };
    flakePath = userFlake.outPath;
  };
  hosts = outputs.nixverse.nodesBy.hosts;
  etc = hostName: name: hosts.${hostName}.config.environment.etc.${name}.source;
  # A store path's name, without its hash.
  storeName = path: lib.substring 44 (-1) (builtins.unsafeDiscardStringContext (toString path));
  # The artifacts makefile's goals, and each artifact's prerequisites and the
  # options its recipe passes to artifacts_process.
  makefile =
    args:
    let
      text = outputs.nixverse.mkArtifactsMakefile ({ system = "x86_64-linux"; } // args);
      # A regex's match of a line, if it matches.
      match = re: line: lib.filter (m: m != null) [ (builtins.match re line) ];
      matches = re: lib.concatMap (match re) (lib.splitString "\n" text);
      words = s: lib.filter (word: word != "") (lib.splitString " " s);
    in
    {
      inherit text;
      goals = words (lib.head (lib.head (matches "all:(.*)")));
      rules = lib.listToAttrs (
        lib.concatMap (
          block:
          let
            lines = lib.splitString "\n" block;
            targets = lib.filter (target: lib.head target != "all") (
              lib.concatMap (match "([a-z0-9-]+):(( [a-z0-9-]+)*)") lines
            );
            target = lib.head targets;
          in
          lib.optional (targets != [ ]) (
            lib.nameValuePair (lib.elemAt target 0) {
              prerequisites = words (lib.elemAt target 1);
              options = lib.listToAttrs (
                lib.concatMap (
                  line:
                  map (option: lib.nameValuePair (lib.elemAt option 0) (lib.elemAt option 1)) (
                    match "\t\t--([a-z-]+) (.*[^ \\\\])( \\\\)?" line
                  )
                ) lines
              );
            }
          )
        ) (lib.splitString "\n\n" text)
      );
    };
  named = makefile { };
  nodesMakefile = makefile {
    nodeNames = [
      "node0"
      "node1"
    ];
  };
in
{
  # A public output is the committed file, copied into the store on its own,
  # never a path inside the flake's source.
  publicCopiedOnItsOwn = {
    expr =
      let
        path = etc "node0" "ca.crt";
      in
      {
        inSource = lib.hasPrefix "${userFlake}" path;
        name = storeName path;
        content = builtins.readFile path;
      };
    expected = {
      inSource = false;
      name = "artifact-ca-cert";
      content = builtins.readFile ./artifacts/results/ca/outputs/cert;
    };
  };
  # A secret output is a sops-nix secret like any other, whose name and options
  # are the host's to choose, from the file encrypted to only that host.
  sopsSecret = {
    expr = lib.mapAttrs (_: secret: {
      inherit (secret) artifact format path;
      sopsFile = storeName secret.sopsFile;
    }) hosts.node0.config.sops.secrets;
    expected = {
      plain = {
        artifact = null;
        format = "yaml";
        path = "/run/secrets/plain";
        sopsFile = "plain.yaml";
      };
      serverKey = {
        artifact = {
          name = "server-node0";
          output = "key";
          built = true;
        };
        format = "binary";
        path = "/run/server.key";
        sopsFile = "artifact-secret-server-node0-key";
      };
      token = {
        artifact = {
          name = "token";
          output = "out";
          built = false;
        };
        format = "binary";
        path = "/run/secrets/token";
        sopsFile = "artifact-secret-token-out";
      };
    };
  };
  # One that hasn't been built still evaluates, so that nixverse can tell to
  # build it, but the host's system doesn't.
  unbuiltSecret = {
    expr = map (a: a.message) (
      lib.filter (a: !a.assertion && lib.hasInfix "artifact" a.message) hosts.node0.config.assertions
    );
    expected = [
      "The secret output out of artifact token hasn't been built for this host yet, run: nixverse node build node0"
    ];
  };
  sopsFileIsTheHosts = {
    expr = builtins.readFile hosts.node0.config.sops.secrets.serverKey.sopsFile;
    expected = builtins.readFile ./private/artifacts/results/server-node0/hosts/node0/key;
  };
  # A host not using any still gets the option, to define one.
  noSecretsForOtherHosts = {
    expr = hosts.node1.config.sops.secrets;
    expected = { };
  };
  # Every artifact is built for hosts, whichever they use.
  nodesGoals = {
    expr = {
      inherit (nodesMakefile) goals;
    };
    expected = {
      goals = [
        "ca"
        "files"
        "local"
        "note"
        "profile"
        "server-node0"
        "server-node1"
        "token"
      ];
    };
  };
  # The hosts a recipe names are the hosts looked at that use a secret output,
  # which that output is encrypted to.
  recipeHosts = {
    expr = lib.mapAttrs (_: rule: rule.options.hosts or null) nodesMakefile.rules;
    expected = {
      ca = null;
      files = null;
      local = null;
      note = null;
      profile = null;
      server-node0 = "key:node0:nodes/node0";
      server-node1 = null;
      token = "out:node0:nodes/node0";
    };
  };
  # What each kind of output has, and an artifact stands for its out.
  outputKinds = {
    expr =
      let
        attrs = lib.mapAttrs (
          _: value:
          lib.attrNames (
            lib.intersectAttrs {
              path = null;
              sopsSecret = null;
            } value
          )
        );
        inherit (hosts.node0.my) artifacts;
      in
      {
        ca = attrs { inherit (artifacts.ca) cert key; };
        copy = artifacts.profile ? copy;
        artifacts = attrs {
          inherit (artifacts)
            ca
            local
            profile
            token
            ;
        };
      };
    expected = {
      ca = {
        cert = [ "path" ];
        key = [
          "path"
          "sopsSecret"
        ];
      };
      copy = false;
      artifacts = {
        ca = [ ];
        local = [ ];
        profile = [ "path" ];
        token = [
          "path"
          "sopsSecret"
        ];
      };
    };
  };
  # A private output is kept in the private directory.
  privateOutput = {
    expr = {
      inherit (hosts.node0.my.artifacts.note) outputs;
      content = builtins.readFile hosts.node0.my.artifacts.note.path;
    };
    expected = {
      outputs.out = "private";
      content = "note\n";
    };
  };
  # Which hosts use each secret output, like the hosts playing a service's role.
  nodesByArtifacts = {
    expr = lib.mapAttrs (
      _: outputs: lib.mapAttrs (_: lib.attrNames) outputs
    ) outputs.nixverse.nodesBy.artifacts;
    expected = {
      server-node0.key = [ "node0" ];
      token.out = [ "node0" ];
    };
  };
  # What a host has in system.extraDependencies tells which fs outputs it uses.
  fsOutput = {
    expr = map storeName hosts.node0.config.system.extraDependencies;
    expected = [ "artifact-files-out" ];
  };
  # An artifact with only fs outputs is only built for the hosts using it.
  fsArtifactUnused = {
    expr = lib.elem "files" (makefile { nodeNames = [ "node1" ]; }).goals;
    expected = false;
  };
  fsCopied = {
    expr = lib.filter (lib.hasInfix "artifacts_copy_fs") (lib.splitString "\n" nodesMakefile.text);
    expected = [
      "\tartifacts_copy_fs node0 nodes/node0 files/out"
      "\tartifacts_copy_fs node1 nodes/node1 ''"
    ];
  };
  # What garbage collection keeps: the artifacts defined, and which host uses
  # which secret output.
  usedArtifacts = {
    expr = outputs.nixverse.getUsedArtifacts "x86_64-linux";
    expected = "ca files local note profile server-node0 server-node1 token server-node0:key:node0 token:out:node0";
  };
  # Groups are like group nodes: their direct artifacts and groups, and their
  # artifacts at any depth, with and without the groups.
  groupStructure = {
    expr =
      let
        inherit (hosts.node0.my) artifacts;
        names = lib.attrNames;
      in
      {
        children = names artifacts.hosts.children;
        descendants = names artifacts.hosts.descendants;
        artifacts = names artifacts.hosts.artifacts;
        types = lib.mapAttrs (_: entry: entry.type) artifacts.hosts.children;
      };
    expected = {
      children = [
        "profiles"
        "server-node0"
        "server-node1"
      ];
      descendants = [
        "local"
        "profile"
        "profiles"
        "server-node0"
        "server-node1"
      ];
      artifacts = [
        "local"
        "profile"
        "server-node0"
        "server-node1"
      ];
      types = {
        profiles = "artifact-group";
        server-node0 = "artifact";
        server-node1 = "artifact";
      };
    };
  };
  # Dependencies come from what a command interpolates, and are the
  # artifact's prerequisites.
  deps = {
    expr = lib.mapAttrs (name: rule: {
      inherit (rule) prerequisites;
      deps = rule.options.deps or null;
      check = lib.hasInfix "${name}: private export ARTIFACT_CHECK" named.text;
    }) named.rules;
    expected = {
      ca = {
        prerequisites = [ ];
        deps = null;
        check = false;
      };
      files = {
        prerequisites = [ ];
        deps = null;
        check = false;
      };
      local = {
        prerequisites = [ ];
        deps = null;
        check = false;
      };
      note = {
        prerequisites = [ ];
        deps = null;
        check = false;
      };
      profile = {
        prerequisites = [ "ca" ];
        deps = "ca:cert:public";
        check = false;
      };
      server-node0 = {
        prerequisites = [ "ca" ];
        deps = "'ca:cert:public ca:key:secret'";
        check = true;
      };
      server-node1 = {
        prerequisites = [ "ca" ];
        deps = "'ca:cert:public ca:key:secret'";
        check = true;
      };
      token = {
        prerequisites = [ ];
        deps = null;
        check = false;
      };
    };
  };
  # The commands are in the makefile as written, each output they interpolate
  # written as where artifacts_process puts its files.
  commands = {
    expr = lib.all (part: lib.hasInfix part named.text) [
      ''
        define server-node0_build
        openssl ecparam -genkey -name prime256v1 -noout -out $key
        openssl req -new -key $key -subj /CN=node0 |
          openssl x509 -req -CA @ca:cert@ -CAkey @ca:key@ -out $cert
        endef
        server-node0: private export ARTIFACT_BUILD = $(value server-node0_build)
        define server-node0_check
        test -s $cert
        endef
        server-node0: private export ARTIFACT_CHECK = $(value server-node0_check)
        server-node0: ca
      ''
    ];
    expected = true;
  };
  # The command a build hash covers has no store hashes in it.
  commandHash = {
    expr = named.rules.profile.options.command-hash;
    expected = builtins.hashString "sha256" ''
      mkdir $out
      cat /nix/store/artifact-ca-cert >$out/profile.conf
      cp $out/profile.conf $copy
    '';
  };
  # A group named stands for the artifacts under it, at any depth, and no host
  # is looked at.
  namedGoals = {
    expr = map (names: (makefile { inherit names; }).goals) [
      [
        "ca"
        "profiles"
      ]
      [ "hosts" ]
    ];
    expected = [
      [
        "ca"
        "local"
        "profile"
      ]
      [
        "local"
        "profile"
        "server-node0"
        "server-node1"
      ]
    ];
  };
  # Without any named, every artifact is, for no host.
  noneNamed = {
    expr = {
      inherit (named) goals;
    };
    expected = {
      goals = lib.attrNames named.rules;
    };
  };
  unknownName = {
    expr = (makefile { names = [ "node0" ]; }).goals;
    expectedError = {
      type = "ThrownError";
      msg = "Unknown artifact or group of artifacts node0";
    };
  };
}
