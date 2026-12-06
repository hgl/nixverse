# Files a deploy copies to a node must end up with the owners its tmpfiles
# rules declare, using the rsync_fs and tmpfiles_fs functions a deploy runs,
# without applying rules that don't cover them.
{ pkgs, ... }:
let
  sshKeys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  # The whole directory, since utils.sh sources the files next to it.
  utils = "${../../pkgs/nixverse/share}/utils.sh";
in
{
  name = "deploy-tmpfiles";

  nodes = {
    deployer = {
      environment.systemPackages = [ pkgs.rsync ];
      programs.ssh.extraConfig = ''
        Host target
          User root
          IdentityFile /etc/ssh-key
          StrictHostKeyChecking no
          UserKnownHostsFile /dev/null
      '';
      environment.etc.ssh-key = {
        source = sshKeys.snakeOilEd25519PrivateKey;
        mode = "0600";
      };
    };

    target = {
      environment.systemPackages = [ pkgs.rsync ];
      services.openssh.enable = true;
      users.users.root.openssh.authorizedKeys.keys = [ sshKeys.snakeOilEd25519PublicKey ];
      users.groups.app = { };
      users.users.app = {
        isSystemUser = true;
        group = "app";
      };
      users.groups.other = { };
      users.users.other = {
        isSystemUser = true;
        group = "other";
      };
      systemd.tmpfiles.rules = [
        "d /var/lib/app 0755 app app -"
        "Z /var/lib/app - app app -"
        # Cover no copied path, so a deploy must leave them alone.
        "d /var/lib/other 0755 other other -"
        "Z /var/lib/other - other other -"
      ];
    };
  };

  testScript = ''
    def deployer_sh(command):
        return f"bash -c '. ${utils}; {command}'"

    start_all()
    target.wait_for_unit("sshd.service")
    deployer.wait_until_succeeds("ssh -o ConnectTimeout=5 target true")

    # Out of line with its rule, so applying it would show.
    target.succeed("touch /var/lib/other/file")

    deployer.succeed(
        "mkdir -p /tmp/fs/var/lib/app/sub /tmp/fs/etc"
        + " && echo data >/tmp/fs/var/lib/app/sub/file"
        + " && echo data >/tmp/fs/etc/unruled"
    )
    deployer.succeed(deployer_sh("rsync_fs target /tmp/fs"))

    with subtest("rsync leaves the files to root"):
        target.succeed("[ $(stat -c %U /var/lib/app/sub/file) = root ]")

    deployer.succeed(deployer_sh("tmpfiles_fs target /tmp/fs"))

    def owner(path):
        return target.succeed(f"stat -c %U:%G {path}").strip()

    with subtest("a copied file gets the owner of a parent's recursive rule"):
        assert owner("/var/lib/app/sub/file") == "app:app", owner("/var/lib/app/sub/file")
        assert owner("/var/lib/app/sub") == "app:app", owner("/var/lib/app/sub")

    with subtest("a copied file without rules keeps rsync's owner"):
        assert owner("/etc/unruled") == "root:root", owner("/etc/unruled")

    with subtest("rules that cover no copied path aren't applied"):
        assert owner("/var/lib/other/file") == "root:root", owner("/var/lib/other/file")
  '';
}
