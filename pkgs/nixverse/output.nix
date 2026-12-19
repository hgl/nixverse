{
  lib,
  lib',
  userLib,
  inputs,
  userFlakePath,
  userNodes,
}:
let
  inherit (userNodes) nodes;
  ancestorsDesc =
    node: if node.parent == null then [ ] else [ node.parent.dir ] ++ ancestorsDesc node.parent;
in
{
  getNodeNames =
    nodeNames:
    lib.attrNames (
      lib.mergeAttrsList (
        map (
          nodeName:
          let
            node = nodes.${nodeName};
          in
          assert lib.assertMsg (lib.hasAttr nodeName nodes) "Unknown node ${nodeName}";
          {
            host = {
              ${nodeName} = true;
            };
            group = lib.mapAttrs (nodeName: node: true) node.hosts;
          }
          .${node.type}
        ) nodeNames
      )
    );
  validNodeName =
    nodeName:
    assert lib.assertMsg (lib.hasAttr nodeName nodes) "Unknown node ${nodeName}";
    assert lib.assertMsg (nodes.${nodeName}.type == "host") "${nodeName} is a group, not a node";
    true;
  getNodesMakefile =
    nodeNames: lib.concatLines (map (nodeName: "$(eval $(call DefineNode,${nodeName}))") nodeNames);
  getSecretsMakefile =
    nodeNames:
    lib.concatLines (
      map (
        nodeName:
        let
          node = nodes.${nodeName};
        in
        "$(eval $(call DefineNodeSecrets,${nodeName},${node.dir}))"
      ) nodeNames
      ++ [
        "$(eval $(call DefineNodesSecrets,${toString nodeNames}))"
      ]
    );
  getNodesSecrets =
    secrets: nodeNames:
    let
      removeHiddenSecrets =
        attrs:
        if lib.isAttrs attrs then
          lib.concatMapAttrs (
            k: v:
            let
              removed = removeHiddenSecrets v;
            in
            lib.optionalAttrs (!lib.hasPrefix "_" k && removed != { }) { ${k} = removed; }
          ) attrs
        else if lib.isList attrs then
          map removeHiddenSecrets attrs
        else
          attrs;
    in
    lib.genAttrs nodeNames (nodeName: {
      "secrets.json" = builtins.toJSON (removeHiddenSecrets (secrets.nodes.${nodeName}));
    });
  getFSEntries =
    nodeNames:
    lib.concatLines (
      map (
        nodeName:
        let
          node = nodes.${nodeName};
          # Leaf-to-root ancestor group dirs so closer groups override shallower ones.
          groupDirs = ancestorsDesc node;
        in
        "${nodeName},${node.dir},${toString groupDirs}"
      ) nodeNames
    );
  userMakefile = lib.concatLines (
    lib.concatAttrValues (
      lib.mapAttrs (
        nodeName: node:
        {
          host = [
            ".PHONY: nodes/${nodeName}"
            "node_${nodeName}_os := ${node.meta.os}"
            "node_${nodeName}_channel := ${node.meta.channel}"
          ];
          group = [
            ".PHONY: nodes/${nodeName}"
            "nodes/${nodeName}: ${
              toString (map (descendantName: "nodes/${descendantName}") (lib.attrNames node.descendants))
            }"
            "group_${nodeName}_nodes := ${toString (lib.attrNames node.hosts)}"
          ];
        }
        .${node.type}
      ) nodes
    )
  );
  getNodeInstallCommands =
    {
      nodeNames,
      userFlakeSourcePath,
      reboot,
      lustrate,
      generateHardwareConfig,
    }:
    map (
      nodeName:
      let
        node = nodes.${nodeName};
        targetHostArg = lib.escapeShellArg node.meta.install.targetHost;
        sshOpts = "${lib.escapeShellArg (map (opt: "-o ${lib.escapeShellArg opt}") node.meta.install.sshOpts)}";
        hwFileArg = lib.escapeShellArg "${userFlakeSourcePath}/${node.dir}/hardware-configuration.nix";
        flakeArg = "--flake ${lib.escapeShellArg "${userFlakeSourcePath}#${nodeName}"}";
        fsDirArg = lib.escapeShellArg "${userFlakeSourcePath}/build/nodes/${nodeName}/fs";
        generateHwCommand = lib.optionalString generateHardwareConfig ''
          if [[ ! -e ${hwFileArg} ]]; then
            ssh ${targetHostArg} nixos-generate-config \
              --show-hardware-config >${hwFileArg}
            git add --intent-to-add --force ${hwFileArg}
          fi
        '';
      in
      assert lib.assertMsg (
        node.meta.os != "darwin"
      ) "Deploy to the darwin node ${nodeName} directly to install nix-darwin";
      assert lib.assertMsg (
        node.meta.install.targetHost != null
      ) "Missing meta configuration install.targetHost for node ${nodeName}";
      {
        name = nodeName;
        command =
          if lustrate then
            ''
              set -euo pipefail

              cmd=$(cat <<'EOF'
              set -euo pipefail

              mem_swap_less_than_1g() {
                awk '
                  BEGIN { size = 0 }
                  /^MemTotal:/ { size += $2 }
                  /^SwapTotal:/ { size += $2 }
                  END { exit (size < 1024 * 1024 ? 0 : 1) }
                ' /proc/meminfo
              }
              if mem_swap_less_than_1g; then
                dd if=/dev/zero of=/swapfile bs=1M count=1024
                chmod 600 /swapfile
                mkswap /swapfile
                swapon /swapfile
              fi
              tar -C / -xf- --no-same-owner || [[ $? = 2 ]]
              if ! command -v nix &>/dev/null; then
                install_url='https://artifacts.nixos.org/experimental-installer'
                curl --fail --silent --show-error --location --proto =https \
                  --tlsv1.2 --location "$install_url" | sh -s -- install --no-confirm
                . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
              fi

              : >/etc/NIXOS
              cat <<EOF2 >/etc/NIXOS_LUSTRATE
              /etc/ssh/ssh_host_ed25519_key
              /etc/ssh/ssh_host_ed25519_key.pub
              EOF2

              nix profile add nixpkgs#nixos-install-tools
              if [[ -d /boot/efi ]]; then
                umount /boot/efi
              fi
              find /boot -mindepth 1 -delete
              EOF
              )
              if [[ -d ${fsDirArg} ]]; then
                tar -C ${fsDirArg} -cpf- .
              else
                :
              fi | ssh ${targetHostArg} "$cmd"

              ${generateHwCommand}
              NIX_SSHOPTS=${sshOpts} nixos-rebuild boot \
                --install-bootloader --target-host ${targetHostArg} ${flakeArg} \
                ${lib.optionalString node.meta.install.useSubstitutes "--use-substitutes"} \
                ${lib.optionalString node.meta.install.useRemoteSudo "--use-remote-sudo"} \
                "$@"
              ssh ${targetHostArg} reboot
            ''
          else
            ''
              if [[ -d ${fsDirArg} ]]; then
                set -- --extra-files ${fsDirArg}
              fi
              nixos-anywhere --no-disko-deps \
                ${flakeArg} ${sshOpts} \
                --build-on ${if node.meta.install.buildOnRemote then "remote" else "local"} \
                --phases disko,install${lib.optionalString reboot ",reboot"} \
                ${lib.optionalString (!node.meta.install.useSubstitutes) "--no-substitute-on-destination"} \
                ${lib.optionalString generateHardwareConfig "--generate-hardware-config nixos-generate-config ${hwFileArg}"} \
                "$@" ${targetHostArg}
            '';
      }
    ) nodeNames;
  getNodeBuildCommands =
    nodeNames:
    map (
      nodeName:
      let
        node = nodes.${nodeName};
        attrPath =
          {
            nixos = "nixosConfigurations.${nodeName}.config.system.build.toplevel";
            darwin = "darwinConfigurations.${nodeName}.system";
          }
          .${node.meta.os};
      in
      {
        name = nodeName;
        command = "nix build --no-link --show-trace ${lib.escapeShellArg "${userFlakePath}#${attrPath}"}";
      }
    ) nodeNames;
  getNodeDeployCommands =
    {
      nodeNames,
      userFlakeSourcePath,
      nixversePath,
      dryRun,
      ephemeral,
      reboot,
      confirmTimeout,
    }:
    let
      localNodeNames = lib.filter (nodeName: nodes.${nodeName}.meta.deploy.targetHost == null) nodeNames;
    in
    assert lib.assertMsg (
      lib.length localNodeNames <= 1
    ) "Deploying multiple local nodes in parallel is not allowed";
    map (
      nodeName:
      let
        node = nodes.${nodeName};
        targetHost = lib.optionalString (
          node.meta.deploy.targetHost != null
        ) "--target-host ${lib.escapeShellArg node.meta.deploy.targetHost}";
        buildHost = lib.optionalString (
          node.meta.deploy.targetHost != null && node.meta.deploy.buildOnRemote
        ) "--build-host ${lib.escapeShellArg node.meta.deploy.targetHost}";
        useSubstitutes = lib.optionalString (node.meta.deploy.useSubstitutes) "--use-substitutes";
        useRemoteSudo = lib.optionalString (node.meta.deploy.useRemoteSudo) "--use-remote-sudo";
        sshOpts = map (opt: "-o ${lib.escapeShellArg opt}") node.meta.deploy.sshOpts;
        common = "--flake '${userFlakePath}#${nodeName}' --show-trace";
        rebuildAction =
          if dryRun then
            "build"
          else if ephemeral then
            "test"
          else if reboot then
            "boot"
          else
            "switch";
        # Activating can restart the network, and a router's address can change
        # when it does. The connection then dies without the node closing it, so
        # ssh would wait on it for many minutes, long past the time the node
        # waits before switching back. Probing it lets the deploy notice within
        # 15s and go on to confirm.
        rebuildSshOpts =
          sshOpts
          ++ lib.optionals confirm [
            "-o ServerAliveInterval=5"
            "-o ServerAliveCountMax=3"
          ];
        rebuild =
          {
            nixos = "NIX_SSHOPTS=${lib.escapeShellArg rebuildSshOpts} nixos-rebuild ${rebuildAction} ${targetHost} ${buildHost} ${useSubstitutes} ${useRemoteSudo} ${common}";
            darwin = "sudo darwin-rebuild ${if dryRun then "build" else "switch"} ${common}";
          }
          .${node.meta.os};
        # A remote node activating the new system now switches back to the
        # current one by itself unless the deploy can still reach it afterwards.
        # A reboot is covered by the boot loader instead.
        confirm =
          node.meta.deploy.targetHost != null
          && node.meta.os == "nixos"
          && lib.elem rebuildAction [
            "switch"
            "test"
          ]
          && confirmTimeout > 0;
        confirmArgs = lib.concatStringsSep " " (
          [
            (lib.escapeShellArg node.meta.deploy.targetHost)
            (lib.escapeShellArg (lib.optionalString node.meta.deploy.useRemoteSudo "sudo"))
            (toString confirmTimeout)
          ]
          ++ sshOpts
        );
        # Once the new system is active, give the copied files the owners and
        # modes its tmpfiles rules declare. A reboot applies them by itself.
        applyTmpfiles =
          node.meta.os == "nixos"
          && lib.elem rebuildAction [
            "switch"
            "test"
          ];
        tmpfiles = "tmpfiles_fs ${
          lib.escapeShellArg (if node.meta.deploy.targetHost != null then node.meta.deploy.targetHost else "")
        } ${lib.escapeShellArg "${userFlakeSourcePath}/build/nodes/${nodeName}/fs"}";
        rebootCommand =
          if node.meta.deploy.targetHost != null then
            "ssh ${lib.concatStringsSep " " sshOpts} ${lib.escapeShellArg node.meta.deploy.targetHost} ${lib.optionalString node.meta.deploy.useRemoteSudo "sudo "}reboot"
          else
            "reboot";
      in
      assert lib.assertMsg (
        reboot -> node.meta.os == "nixos"
      ) "--reboot is only supported for a NixOS node, which ${nodeName} is not";
      assert lib.assertMsg (
        ephemeral -> node.meta.os == "nixos"
      ) "--ephemeral is only supported for a NixOS node, which ${nodeName} is not";
      {
        name = nodeName;
        command = lib.concatLines (
          [ "set -e" ]
          # Copy the files before activating, so the new generation finds them.
          # Locally only on NixOS, where the deploy already runs as root.
          ++ lib.optionals (!dryRun && (node.meta.deploy.targetHost != null || node.meta.os == "nixos")) [
            ". ${lib.escapeShellArg "${nixversePath}/share/nixverse/utils.sh"}"
            "rsync_fs ${
              lib.escapeShellArg (if node.meta.deploy.targetHost != null then node.meta.deploy.targetHost else "")
            } ${lib.escapeShellArg "${userFlakeSourcePath}/build/nodes/${nodeName}/fs"}"
          ]
          ++ (
            if confirm then
              [
                "start_revert_timer ${confirmArgs}"
                "status=0"
                "${rebuild} || status=$?"
                "confirm_deploy ${confirmArgs}"
              ]
              ++ lib.optional applyTmpfiles "${tmpfiles} || status=$?"
              ++ [ "exit \"$status\"" ]
            else
              [ rebuild ] ++ lib.optional applyTmpfiles tmpfiles
          )
          ++ lib.optional reboot rebootCommand
        );
      }
    ) nodeNames;
  getNodeUpdateHwCommands =
    {
      nodeNames,
      userFlakeSourcePath,
    }:
    map (
      nodeName:
      let
        node = nodes.${nodeName};
        sshOpts = lib.concatStringsSep " " (map (opt: "-o ${lib.escapeShellArg opt}") node.meta.deploy.sshOpts);
        hwFileArg = lib.escapeShellArg "${userFlakeSourcePath}/${node.dir}/hardware-configuration.nix";
        noFilesystemsArg = lib.optionalString (node.diskConfigPaths != [ ]) " --no-filesystems";
      in
      assert lib.assertMsg (
        node.meta.os == "nixos"
      ) "Updating hardware configuration is only supported for a NixOS node, which ${nodeName} is not";
      assert lib.assertMsg (
        node.meta.deploy.targetHost != null
      ) "Missing meta configuration deploy.targetHost for node ${nodeName}";
      {
        name = nodeName;
        command = ''
          set -euo pipefail

          hw=$(ssh ${sshOpts} ${lib.escapeShellArg node.meta.deploy.targetHost} \
            nixos-generate-config --show-hardware-config${noFilesystemsArg})
          if [[ -e ${hwFileArg} ]]; then
            printf '%s\n' "$hw" >${hwFileArg}
          else
            printf '%s\n' "$hw" >${hwFileArg}
            git add --intent-to-add --force ${hwFileArg}
          fi
        '';
      }
    ) nodeNames;
  getNodeRsyncCommands =
    nodeNames: userFlakeSourcePath: nixversePath:
    let
      localNodeNames = lib.filter (nodeName: nodes.${nodeName}.meta.deploy.targetHost == null) nodeNames;
    in
    assert lib.assertMsg (
      lib.length localNodeNames <= 1
    ) "Deploying multiple local nodes in parallel is not allowed";
    lib.concatMap (
      nodeName:
      let
        node = nodes.${nodeName};
      in
      lib.optional (node.meta.deploy.targetHost != null) {
        name = nodeName;
        command = lib.concatLines (
          [
            ". ${nixversePath}/share/nixverse/utils.sh"
            "rsync_fs '${node.meta.deploy.targetHost}' '${userFlakeSourcePath}/build/nodes/${nodeName}/fs'"
          ]
          ++ lib.optional (
            node.meta.os == "nixos"
          ) "tmpfiles_fs '${node.meta.deploy.targetHost}' '${userFlakeSourcePath}/build/nodes/${nodeName}/fs'"
        );
      }
    ) nodeNames;
}
