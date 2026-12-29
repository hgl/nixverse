# A remote deploy's new system must be kept when the deployer can reach the
# node again, and switched back by the node itself when it can't, using the
# start_revert_timer and confirm_deploy functions a deploy runs.
#
# The target can switch to two systems: `good`, and `noaccess`, whose firewall
# refuses new SSH connections while keeping open ones, so only a fresh
# connection tells the difference.
{ lib, pkgs, ... }:
let
  sshKeys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  # The whole directory, since utils.sh sources the files next to it.
  utils = "${../../pkgs/nixverse/share}/utils.sh";
  # Units don't have it in their PATH.
  sleep = lib.getExe' pkgs.coreutils "sleep";
in
{
  name = "deploy-confirm";

  nodes = {
    deployer = {
      programs.ssh.extraConfig = ''
        Host target
          User root
          IdentityFile /etc/ssh-key
          StrictHostKeyChecking no
          UserKnownHostsFile /dev/null
        # Like target, but sharing connections.
        Host shared
          HostName target
          User root
          IdentityFile /etc/ssh-key
          StrictHostKeyChecking no
          UserKnownHostsFile /dev/null
          ControlMaster auto
          ControlPath /run/ssh-shared
          ControlPersist 10m
      '';
      environment.etc.ssh-key = {
        source = sshKeys.snakeOilEd25519PrivateKey;
        mode = "0600";
      };
    };

    target = {
      system.switch.enable = true;
      services.openssh.enable = true;
      users.users.root.openssh.authorizedKeys.keys = [ sshKeys.snakeOilEd25519PublicKey ];
      environment.etc.marker.text = lib.mkDefault "base";
      specialisation = {
        good.configuration.environment.etc.marker.text = "good";
        noaccess.configuration = {
          environment.etc.marker.text = "noaccess";
          services.openssh.openFirewall = lib.mkForce false;
        };
      };
    };
  };

  testScript = ''
    timeout = 15

    def deployer_sh(command):
        return f"bash -c '. ${utils}; {command}'"

    def arm():
        deployer.succeed(deployer_sh(f"start_revert_timer target \"\" {timeout}"))

    def activate(name):
        # As nixos-rebuild does, over the deploy's own connection.
        deployer.succeed(
            "ssh target 'system=/run/booted-system/specialisation/" + name
            + "; nix-env --profile /nix/var/nix/profiles/system --set $system"
            + " && $system/bin/switch-to-configuration switch'"
        )

    def confirm():
        return deployer_sh(f"confirm_deploy target \"\" {timeout}")

    def active():
        return target.succeed("cat /etc/marker").strip()

    start_all()
    target.wait_for_unit("sshd.service")
    deployer.wait_until_succeeds("ssh -o ConnectTimeout=5 target true")

    with subtest("copying the new system takes none of the time"):
        arm()
        target.sleep(timeout + 10)
        target.succeed("systemctl is-active nixverse-revert.service")
        assert active() == "base", active()
        deployer.succeed(confirm())
        target.fail("systemctl is-active nixverse-revert.service")

    with subtest("a reachable system is kept"):
        arm()
        activate("good")
        deployer.succeed(confirm())
        target.sleep(timeout + 10)
        assert active() == "good", active()
        target.succeed("test $(readlink -f /nix/var/nix/profiles/system) = $(readlink -f /run/current-system)")

    with subtest("an unreachable system is switched back"):
        arm()
        activate("noaccess")
        deployer.fail(confirm())
        target.wait_until_succeeds("grep -qx good /etc/marker", timeout=120)
        target.succeed("test $(readlink -f /nix/var/nix/profiles/system) = $(readlink -f /run/current-system)")
        deployer.wait_until_succeeds("ssh -o ConnectTimeout=5 target true", timeout=60)

    with subtest("a connection shared with the deploy isn't reused after confirming"):
        deployer.succeed("ssh shared true && ssh -O check shared")
        deployer.succeed(deployer_sh(f"start_revert_timer shared \"\" {timeout}"))
        deployer.succeed(deployer_sh(f"confirm_deploy shared \"\" {timeout}"))
        deployer.fail("ssh -O check shared")

    with subtest("whether a switch succeeded is known without its connection"):
        succeeded = deployer_sh("switch_succeeded target \"\"")
        run = "systemd-run --collect --service-type=exec --unit=nixos-rebuild-switch-to-configuration "
        for command, check in [("sh -c '${sleep} 5'", deployer.succeed), ("sh -c '${sleep} 5; exit 4'", deployer.fail)]:
            arm()
            target.succeed(run + command)
            check(succeeded)
            deployer.succeed(confirm())
            target.sleep(2)
        # Neither counts for a later deploy that never switched.
        target.succeed(run + "true")
        target.sleep(2)
        arm()
        deployer.fail(succeeded)
        deployer.succeed(confirm())

    with subtest("reaching a node that already switched back doesn't confirm"):
        arm()
        activate("noaccess")
        target.wait_until_succeeds("grep -qx good /etc/marker", timeout=120)
        deployer.wait_until_succeeds("ssh -o ConnectTimeout=5 target true", timeout=60)
        deployer.fail(confirm())
        assert active() == "good", active()
  '';
}
