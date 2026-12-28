#!@shell@
# shellcheck shell=bash
set -euo pipefail
# Make command substitutions exit on error too, which bash turns off in
# them by default.
shopt -s inherit_errexit

export PATH=@path@:$PATH
default_parallel=10
default_confirm_timeout=120

cmd_help() {
	if [[ -z ${1-} ]]; then
		cat <<EOF
Usage: nixverse <command> [<argument>...]

Commands:
  node         manage nodes
  artifacts    build artifacts
  secrets      encrypt or decrypt secrets
  help         show help for a command

Use "nixverse <command> --help" for more information about a command.
EOF
	else
		cmd help "$@"
	fi
}

cmd_help_node() {
	if [[ -z ${1-} ]]; then
		cat <<EOF
Usage: nixverse node <command> [<argument>...]

Manage nodes.

Commands:
  install      install NixOS to nodes
  deploy       manage nodes
  update-hw    update the hardware configurations of nodes
  eval         eval a nix expression against nodes

Use "nixverse node <command> --help" for more information about a command.
EOF
	else
		cmd help node "$@"
	fi
}

cmd_node() {
	cmd node "$@"
}

cmd_help_node_install() {
	cat <<EOF
Usage: nixverse node install [<option>...] <node>...

Install one or more nodes.

Options:
  -p, --parallel <num>      number of nodes to install in parallel (default: 10)
  --lustrate                install using lustrate
  --no-generate-hardware-config
                            do not generate the nodes' hardware-configuration.nix
  -h, --help                show this help
EOF
}
cmd_node_install() {
	local args
	args=$(getopt -n nixverse -o 'hp:' --long 'help,parallel:,no-reboot,lustrate,no-generate-hardware-config' -- "$@")
	eval set -- "$args"
	unset args

	local parallel=$default_parallel
	local lustrate=false
	local reboot=true
	local generate_hardware_config=true
	while true; do
		case $1 in
		-p | --parallel)
			parallel=$2
			if [[ $parallel = 0 || ! $parallel =~ ^[0-9]+$ ]]; then
				echo >&2 "$1 must specify a positive number"
				return 1
			fi
			shift 2
			;;
		--no-reboot)
			reboot=false
			shift
			;;
		--lustrate)
			lustrate=true
			shift
			;;
		--no-generate-hardware-config)
			generate_hardware_config=false
			shift
			;;
		-h | --help)
			cmd help node install
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# = 0 ]]; then
		cmd help node install >&2
		return 1
	fi

	local flake
	flake=$(find_flake)

	# Build the artifacts first, so that the nodes' systems are evaluated with
	# them.
	artifacts_build "$flake" nodeNames "$@"

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local secrets_json
	secrets_json=$(decrypt_secrets --flake "$flake" "$sops_config")

	local dir
	dir=$(
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    lib
    getHostNames
    getNodesMakefile
    getSecrets
    getSecretsMakefile
    getFSEntries
    userMakefile
    getNodeInstallCommands
    ;
  inputNames = lib.splitString " " "$*";
  nodeNames = getHostNames inputNames;
  secrets = getSecrets (builtins.fromJSON $secrets_json);
  secretsNodeNames = lib.intersectLists nodeNames secrets.nodeNames;
in
{
  "nodes.mk" = getNodesMakefile nodeNames;
  "secrets.mk" = getSecretsMakefile secretsNodeNames;
  fsEntries = getFSEntries nodeNames;
  "user.mk" = userMakefile;
  "cmds.json" = builtins.toJSON (
    getNodeInstallCommands {
      inherit nodeNames;
      userFlakeSourcePath = "$flake";
	  reboot = $reboot;
      lustrate = $lustrate;
      generateHardwareConfig = $generate_hardware_config;
    }
  );
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	local nproc
	nproc=$(nproc)

	set -- "${@/#/nodes/}"
	SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
		-f @out@/share/nixverse/Makefile \
		-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
		-f <(fs_makefile <"$dir/fsEntries") \
		"$@"

	if [[ -e $flake/Makefile || -e $flake/private/Makefile ]]; then
		nix run "$flake#make" -- -j $((nproc + 1)) -C "$flake" -f <(
			cat <<EOF
include $dir/user.mk
-include Makefile
-include private/Makefile
EOF
		) "$@"
	fi

	parallel-run "$parallel" "$dir/cmds.json"
}

cmd_help_node_build() {
	cat <<EOF
Usage: nixverse node build [<option>...] <node>...

Run one or more nodes' makefile and build the configurations.

Options:
  -p, --parallel <num>      number of nodes to install in parallel (default: 10)
  -h, --help                show this help
EOF
}
cmd_node_build() {
	local args
	args=$(getopt -n nixverse -o 'hp:' --long 'help,parallel:' -- "$@")
	eval set -- "$args"
	unset args

	local parallel=$default_parallel
	while true; do
		case $1 in
		-p | --parallel)
			parallel=$2
			if [[ $parallel = 0 || ! $parallel =~ ^[0-9]+$ ]]; then
				echo >&2 "$1 must specify a positive number"
				return 1
			fi
			shift 2
			;;
		-h | --help)
			cmd help node build
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# = 0 ]]; then
		cmd help node build >&2
		return 1
	fi

	local flake
	flake=$(find_flake)

	# Build the artifacts first, so that the nodes' systems are evaluated with
	# them.
	artifacts_build "$flake" nodeNames "$@"

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local secrets_json
	secrets_json=$(decrypt_secrets --flake "$flake" "$sops_config")

	local dir
	dir=$(
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    lib
    getHostNames
    getNodesMakefile
    getSecrets
    getSecretsMakefile
    getFSEntries
    userMakefile
    getNodeBuildCommands
    ;
  inputNames = lib.splitString " " "$*";
  nodeNames = getHostNames inputNames;
  secrets = getSecrets (builtins.fromJSON $secrets_json);
  secretsNodeNames = lib.intersectLists nodeNames secrets.nodeNames;
in
{
  "nodes.mk" = getNodesMakefile nodeNames;
  "secrets.mk" = getSecretsMakefile secretsNodeNames;
  fsEntries = getFSEntries nodeNames;
  "user.mk" = userMakefile;
  "cmds.json" = builtins.toJSON (
    getNodeBuildCommands nodeNames
  );
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	local nproc
	nproc=$(nproc)

	set -- "${@/#/nodes/}"
	SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
		-f @out@/share/nixverse/Makefile \
		-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
		-f <(fs_makefile <"$dir/fsEntries") \
		"$@"

	if [[ -e $flake/Makefile || -e $flake/private/Makefile ]]; then
		nix run "$flake#make" -- -j $((nproc + 1)) -C "$flake" -f <(
			cat <<EOF
include $dir/user.mk
-include Makefile
-include private/Makefile
EOF
		) "$@"
	fi

	parallel-run "$parallel" "$dir/cmds.json"
}

cmd_help_node_deploy() {
	cat <<EOF
Usage: nixverse node deploy [<option>...] <node>...

Deploy one or more nodes.

Options:
  -p, --parallel <num>      number of nodes to deploy in parallel (default: 10)
  -n, --dry-run             use {nixos,darwin}-rebuild build
  --ephemeral               use nixos-rebuild test
  --reboot                  deploy with nixos-rebuild boot, then reboot
  --confirm-timeout <sec>   seconds a remote node waits after activating to be
                            reached again before switching back to its previous
                            system, 0 to not wait (default: $default_confirm_timeout)
  -h, --help                show this help
EOF
}
cmd_node_deploy() {
	local args
	args=$(getopt -n nixverse -o 'hnp:' --long 'help,dry-run,parallel:,ephemeral,reboot,confirm-timeout:' -- "$@")
	eval set -- "$args"
	unset args

	local parallel=$default_parallel
	local dryRun=false
	local ephemeral=false
	local reboot=false
	local confirmTimeout=$default_confirm_timeout
	while true; do
		case $1 in
		--confirm-timeout)
			confirmTimeout=$2
			if [[ ! $confirmTimeout =~ ^[0-9]+$ ]]; then
				echo >&2 "$1 must specify a number of seconds"
				return 1
			fi
			shift 2
			;;
		-p | --parallel)
			parallel=$2
			if [[ $parallel = 0 || ! $parallel =~ ^[0-9]+$ ]]; then
				echo >&2 "$1 must specify a positive number"
				return 1
			fi
			shift 2
			;;
		-n | --dry-run)
			dryRun=true
			shift
			;;
		--ephemeral)
			ephemeral=true
			shift
			;;
		--reboot)
			reboot=true
			shift
			;;
		-h | --help)
			cmd help node deploy
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	local deployModes=0
	if [[ $dryRun = true ]]; then
		deployModes=$((deployModes + 1))
	fi
	if [[ $ephemeral = true ]]; then
		deployModes=$((deployModes + 1))
	fi
	if [[ $reboot = true ]]; then
		deployModes=$((deployModes + 1))
	fi
	if ((deployModes > 1)); then
		echo >&2 "--dry-run, --ephemeral, and --reboot are mutually exclusive"
		return 1
	fi

	if [[ $# = 0 ]]; then
		cmd help node deploy >&2
		return 1
	fi

	local flake
	flake=$(find_flake)

	# Build the artifacts first, so that the nodes' systems are evaluated with
	# them.
	artifacts_build "$flake" nodeNames "$@"

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local secrets_json
	secrets_json=$(decrypt_secrets --flake "$flake" "$sops_config")

	local dir
	dir=$(
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    lib
    getHostNames
    getNodesMakefile
    getSecrets
    getSecretsMakefile
    getFSEntries
    userMakefile
    getNodeDeployCommands
    ;
  inputNames = lib.splitString " " "$*";
  nodeNames = getHostNames inputNames;
  secrets = getSecrets (builtins.fromJSON $secrets_json);
  secretsNodeNames = lib.intersectLists nodeNames secrets.nodeNames;
in
{
  "nodes.mk" = getNodesMakefile nodeNames;
  "secrets.mk" = getSecretsMakefile secretsNodeNames;
  fsEntries = getFSEntries nodeNames;
  "user.mk" = userMakefile;
  "cmds.json" = builtins.toJSON (
    getNodeDeployCommands {
      inherit nodeNames;
      userFlakeSourcePath = "$flake";
      nixversePath = "@out@";
      dryRun = $dryRun;
      ephemeral = $ephemeral;
      reboot = $reboot;
      confirmTimeout = $confirmTimeout;
    }
  );
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	local nproc
	nproc=$(nproc)

	set -- "${@/#/nodes/}"
	SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
		-f @out@/share/nixverse/Makefile \
		-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
		-f <(fs_makefile <"$dir/fsEntries") \
		"$@"

	if [[ -e $flake/Makefile || -e $flake/private/Makefile ]]; then
		nix run "$flake#make" -- -j $((nproc + 1)) -C "$flake" -f <(
			cat <<EOF
include $dir/user.mk
-include Makefile
-include private/Makefile
EOF
		) "$@"
	fi

	parallel-run "$parallel" "$dir/cmds.json"
}

cmd_help_node_update-hw() {
	cat <<EOF
Usage: nixverse node update-hw [<option>...] <node>...

Update the hardware configuration for one or more nodes,
by running nixos-generate-config on each node over SSH and writing the
result to the node's hardware-configuration.nix.

Options:
  -p, --parallel <num>      number of nodes to update in parallel (default: 10)
  -h, --help                show this help
EOF
}
cmd_node_update-hw() {
	local args
	args=$(getopt -n nixverse -o 'hp:' --long 'help,parallel:' -- "$@")
	eval set -- "$args"
	unset args

	local parallel=$default_parallel
	while true; do
		case $1 in
		-p | --parallel)
			parallel=$2
			if [[ $parallel = 0 || ! $parallel =~ ^[0-9]+$ ]]; then
				echo >&2 "$1 must specify a positive number"
				return 1
			fi
			shift 2
			;;
		-h | --help)
			cmd help node update-hw
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# = 0 ]]; then
		cmd help node update-hw >&2
		return 1
	fi

	local flake
	flake=$(find_flake)

	local dir
	dir=$(
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    lib
    getHostNames
    getNodeUpdateHwCommands
    ;
  inputNames = lib.splitString " " "$*";
  nodeNames = getHostNames inputNames;
in
{
  "cmds.json" = builtins.toJSON (
    getNodeUpdateHwCommands {
      inherit nodeNames;
      userFlakeSourcePath = "$flake";
    }
  );
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	parallel-run "$parallel" "$dir/cmds.json"
}

cmd_node_rsync() {
	local args
	args=$(getopt -n nixverse -o 'hp:' --long 'help,parallel:' -- "$@")
	eval set -- "$args"
	unset args

	local parallel=$default_parallel
	while true; do
		case $1 in
		-p | --parallel)
			parallel=$2
			if [[ $parallel = 0 || ! $parallel =~ ^[0-9]+$ ]]; then
				echo >&2 "$1 must specify a positive number"
				return 1
			fi
			shift 2
			;;
		-h | --help)
			cmd help node rsync
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# = 0 ]]; then
		cmd help node rsync >&2
		return 1
	fi

	local flake
	flake=$(find_flake)

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local secrets_json
	secrets_json=$(decrypt_secrets --flake "$flake" "$sops_config")

	local dir
	dir=$(
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    lib
    getHostNames
    getNodesMakefile
    getSecrets
    getSecretsMakefile
    getFSEntries
    userMakefile
    getNodeRsyncCommands
    ;
  inputNames = lib.splitString " " "$*";
  nodeNames = getHostNames inputNames;
  secrets = getSecrets (builtins.fromJSON $secrets_json);
  secretsNodeNames = lib.intersectLists nodeNames secrets.nodeNames;
in
{
  "nodes.mk" = getNodesMakefile nodeNames;
  "secrets.mk" = getSecretsMakefile secretsNodeNames;
  fsEntries = getFSEntries nodeNames;
  "user.mk" = userMakefile;
  "cmds.json" = builtins.toJSON (
    getNodeRsyncCommands nodeNames "$flake" "@out@"
  );
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	local nproc
	nproc=$(nproc)

	set -- "${@/#/nodes/}"
	SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
		-f @out@/share/nixverse/Makefile \
		-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
		-f <(fs_makefile <"$dir/fsEntries") \
		"$@"

	if [[ -e $flake/Makefile || -e $flake/private/Makefile ]]; then
		nix run "$flake#make" -- -j $((nproc + 1)) -C "$flake" -f <(
			cat <<EOF
include $dir/user.mk
-include Makefile
-include private/Makefile
EOF
		) "$@"
	fi

	parallel-run "$parallel" "$dir/cmds.json"
}
cmd_help_eval() {
	cat <<EOF
Usage: nixverse eval [<option>...] <nix expression>

Evaluate a Nix expression, with these variables available:
  lib           nixpkgs lib
  my.lib        your custom lib
  my.inputs     flake inputs
  my.nodes      every host and group, by name: my.nodes.<name>
  my.nodesBy    hosts, groups, services and modules indexes: my.nodesBy.hosts,
                my.nodesBy.groups, my.nodesBy.services and my.nodesBy.modules

Options:
  -h, --help    show this help
EOF
}
cmd_eval() {
	local args
	args=$(getopt -n nixverse -o 'h' --long 'help' -- "$@")
	eval set -- "$args"
	unset args

	while true; do
		case $1 in
		-h | --help)
			cmd help eval
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# = 0 ]]; then
		cmd help eval >&2
		return 1
	fi

	local expr=$1

	local flake
	flake=$(find_flake)

	eval_flake "$flake" <<EOF
let
  lib = flake.nixverse.inputs.nixpkgs-unstable.lib;
  my = {
    inherit (flake) lib;
    inherit (flake.nixverse) inputs nodes nodesBy;
  };
in
$expr
EOF
}

cmd_help_artifacts() {
	if [[ -z ${1-} ]]; then
		cat <<EOF
Usage: nixverse artifacts <command> [<argument>...]

Build artifacts. Building, deploying and installing nodes already build
every artifact.

Commands:
  build        build artifacts, all or by name
  gc           remove what's left of artifacts that aren't defined or used

Use "nixverse artifacts <command> --help" for more information about a command.
EOF
	else
		cmd help artifacts "$@"
	fi
}

cmd_artifacts() {
	cmd artifacts "$@"
}

cmd_help_artifacts_build() {
	cat <<EOF
Usage: nixverse artifacts build [<option>...] [<artifact>...]

Build the artifacts, and the artifacts they interpolate, that are missing,
stale or no longer valid, the same way building a node does. A stale artifact
with a secret output is kept; to replace it, remove the outputs directory in
its results directory, artifacts/results/<artifact>, which is under private/ if
there's such a directory.

An artifact can also be a group: the name of a directory under artifacts/,
which stands for every artifact under it.

Without any, every artifact is built.

A secret output is encrypted to a host using it when the host is built or
deployed. When one is replaced, that has to be done again for every host using
it.

Options:
  -h, --help    show this help
EOF
}
cmd_artifacts_build() {
	local args
	args=$(getopt -n nixverse -o 'h' --long 'help' -- "$@")
	eval set -- "$args"
	unset args

	while true; do
		case $1 in
		-h | --help)
			cmd help artifacts build
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	local flake
	flake=$(find_flake)

	artifacts_build "$flake" names "$@"
}

cmd_help_artifacts_gc() {
	cat <<EOF
Usage: nixverse artifacts gc [<option>...]

Remove the outputs of artifacts that aren't defined anymore, secrets included,
and the secrets encrypted to hosts that don't use them anymore. Building or
deploying a host never does.

Only git has what's removed afterwards, if it was committed.

Options:
  -h, --help    show this help
EOF
}
cmd_artifacts_gc() {
	local args
	args=$(getopt -n nixverse -o 'h' --long 'help' -- "$@")
	eval set -- "$args"
	unset args

	while true; do
		case $1 in
		-h | --help)
			cmd help artifacts gc
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# != 0 ]]; then
		cmd help artifacts gc >&2
		return 1
	fi

	local flake
	flake=$(find_flake)

	artifacts_gc "$flake"
}

cmd_help_secrets() {
	if [[ -z ${1-} ]]; then
		cat <<EOF
Usage: nixverse secrets <command> [<argument>...]

Manage secrets

Commands:
  edit         edit the secrets
  encrypt      encrypt a file using either the master or node age pubkey
  decrypt      decrypt a file using either the master or node age pubkey
  eval         evaluate a Nix expression against the secrets

Use "nixverse secrets <command> --help" for more information about a command.
EOF
	else
		cmd help secrets "$@"
	fi
}
cmd_secrets() {
	cmd secrets "$@"
}

cmd_help_secrets_edit() {
	cat <<EOF
Usage: nixverse secrets edit [<option>...]

Edit the secrets file.

Options:
  -h, --help    show this help
EOF
}
cmd_secrets_edit() {
	local args
	args=$(getopt -n nixverse -o 'h' --long 'help' -- "$@")
	eval set -- "$args"
	unset args

	while true; do
		case $1 in
		-h | --help)
			cmd help eval
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	local flake
	flake=$(find_flake)

	local secrets_yaml
	secrets_yaml=$(find_secrets_yaml -i "$flake")

	local sops_config
	sops_config=$(find_sops_config "$flake")

	pushd "$flake" >/dev/null
	if [[ -z $secrets_yaml ]]; then
		if [[ -d private ]]; then
			secrets_yaml=$flake/private/secrets.yaml
		else
			secrets_yaml=$flake/secrets.yaml
		fi
		install -m u=rw,go=r @out@/share/nixverse/secrets-template.yaml "$secrets_yaml"
		sops --config "$sops_config" --encrypt --indent 2 --in-place "$secrets_yaml"
		if git rev-parse --is-inside-work-tree >/dev/null; then
			git add --intent-to-add --force "$secrets_yaml"
		fi
	fi
	# sops edits the file in place, so the values left untouched keep their
	# ciphertext. It exits with 200 if nothing is changed.
	local status=0
	sops --config "$sops_config" --indent 2 edit "$secrets_yaml" || status=$?
	if [[ $status != 0 && $status != 200 ]]; then
		return "$status"
	fi
	local secrets_json
	secrets_json=$(decrypt_secrets "$sops_config" "$secrets_yaml")

	local dir
	dir=$(
		umask a=,u=rw
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    getNodesMakefile
    getSecrets
    getSecretsMakefile
    getNodesSecrets
    ;
  secrets = getSecrets (builtins.fromJSON $secrets_json);
in
{
  "nodes.mk" = getNodesMakefile secrets.nodeNames;
  "secrets.mk" = getSecretsMakefile secrets.nodeNames;
  targets = toString (map (name: "nodes/\${name}") secrets.nodeNames);
  "secrets.json" = builtins.toJSON secrets.config;
  nodes = getNodesSecrets secrets.config secrets.nodeNames;
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	mkdir -p "$flake/build"
	mv "$dir/secrets.json" "$flake/build/secrets.json"

	local f
	for f in "$dir"/nodes/*/secrets.json; do
		mkdir -p "$(dirname "build${f#"$dir"}")"
		mv "$f" "build${f#"$dir"}"
	done

	local nproc
	nproc=$(nproc)
	local targets
	targets=$(<"$dir/targets")
	# shellcheck disable=SC2086
	SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
		-f @out@/share/nixverse/Makefile \
		-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
		$targets
}

cmd_help_secrets_encrypt() {
	cat <<EOF
Usage: nixverse secrets encrypt [<option>...] <file>

Encrypt the file using the master age pubkey.
If <file> is -, encrypt the stdin.

Options:
  -n, --node <name>       encrypt using the node's SSH host key instead
  --in-type <type>        type of the input file: yaml, json, binary or dotenv
  --out-type <type>       type of the output file: yaml, json, binary or dotenv
  -i, --in-place          encrypt the file in-place
  -o, --out <file>        output to <file> instead of stdout
  -h, --help              show this help
EOF
}
cmd_secrets_encrypt() {
	local args
	args=$(getopt -n nixverse -o 'hn:io:' --long 'help,node:,--in-type:,--out-type:,in-place,indent:,out:' -- "$@")
	eval set -- "$args"
	unset args

	local node_name=''
	local in_type=''
	local out_type=''
	local in_place=''
	local indent=2
	local out=''
	while true; do
		case $1 in
		-n | --node)
			node_name=$2
			shift 2
			;;
		--in-type)
			in_type=$2
			shift 2
			;;
		--out-type)
			out_type=$2
			shift 2
			;;
		-i | --in-place)
			in_place=1
			shift
			;;
		--indent)
			indent=$1
			shift 2
			;;
		-o | --out)
			out=$2
			shift 2
			;;
		-h | --help)
			cmd help secrets encrypt
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done
	if [[ -n $out && -n $in_place ]]; then
		echo >&2 "--in-place and --out can not both be specified"
		exit 1
	fi
	if [[ $out = - ]]; then
		out=''
	fi

	if [[ $# = 0 ]]; then
		cmd help secrets encrypt >&2
		return 1
	elif [[ $# -gt 1 ]]; then
		echo >&2 "Only one file can be specified"
		exit 1
	fi
	local file=$1

	local flake
	flake=$(find_flake)

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local pubkey=''
	if [[ -n $node_name ]]; then
		pubkey=build/nodes/$node_name/age.pubkey
		local dir
		dir=$(
			eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    validNodeName
    getNodesMakefile
    getSecretsMakefile
	;
  nodeName = "$node_name";
in
assert validNodeName nodeName;
{
  "nodes.mk" = getNodesMakefile [ nodeName ];
  "secrets.mk" = getSecretsMakefile [ nodeName ];
}
EOF
		)
		# shellcheck disable=SC2064
		trap_add "rm -r '$dir'" EXIT

		local nproc
		nproc=$(nproc)

		SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
			-f @out@/share/nixverse/Makefile \
			-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
			"$pubkey"
	fi

	local args=(--indent "$indent")
	if [[ -n $pubkey ]]; then
		args+=(--age "$(<"$pubkey")")
	fi
	if [[ -n $in_type ]]; then
		args+=(--input-type "$in_type")
	fi
	if [[ -n $out_type ]]; then
		args+=(--output-type "$out_type")
	fi
	if [[ -n $in_place ]]; then
		args+=(--in-place)
	elif [[ -n $out ]]; then
		args+=(--output "$out")
	fi
	if [[ $file = - ]]; then
		file=/dev/stdin
	fi
	sops --config "$sops_config" --encrypt "${args[@]}" "$file"
}

cmd_help_secrets_decrypt() {
	cat <<EOF
Usage: nixverse secrets decrypt [<option>...] <file>

Decrypt the file using the master age key.
If <file> is -, decrypt the stdin.

Options:
  -n, --node <name>       decrypt using the node's SSH host key instead
  --in-type <type>        type of the input file: yaml, json, binary or dotenv
  -i, --in-place          decrypt the file in-place
  -o, --out <file>        output to <file> instead of stdout
  -h, --help              show this help
EOF
}
cmd_secrets_decrypt() {
	local args
	args=$(getopt -n nixverse -o 'hn:io:' --long 'help,node:,--in-type:,--out-type:,in-place,out:' -- "$@")
	eval set -- "$args"
	unset args

	local node_name=''
	local in_type=''
	local out_type=''
	local in_place=''
	local out=''
	while true; do
		case $1 in
		-n | --node)
			node_name=$2
			shift 2
			;;
		--in-type)
			in_type=$2
			shift 2
			;;
		--out-type)
			out_type=$2
			shift 2
			;;
		-i | --in-place)
			in_place=1
			shift
			;;
		-o | --out)
			out=$2
			shift 2
			;;
		-h | --help)
			cmd help secrets decrypt
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done
	if [[ -n $out && -n $in_place ]]; then
		echo >&2 "--in-place and --out can not both be specified"
		exit 1
	fi
	if [[ $out = - ]]; then
		out=''
	fi

	if [[ $# = 0 ]]; then
		cmd help secrets decrypt >&2
		return 1
	elif [[ $# -gt 1 ]]; then
		echo >&2 "Only one file can be specified"
		exit 1
	fi
	local file=$1

	local flake
	flake=$(find_flake)

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local key=''
	if [[ -n $node_name ]]; then
		key=build/nodes/$node_name/age.key
		local dir
		dir=$(
			eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    validNodeName
    getNodesMakefile
    getSecretsMakefile
    ;
  nodeName = "$node_name";
in
assert validNodeName nodeName;
{
  "nodes.mk" = getNodesMakefile [ nodeName ];
  "secrets.mk" = getSecretsMakefile [ nodeName ];
}
EOF
		)
		# shellcheck disable=SC2064
		trap_add "rm -r '$dir'" EXIT

		local nproc
		nproc=$(nproc)

		SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" \
			-f @out@/share/nixverse/Makefile \
			-f "$dir/nodes.mk" -f "$dir/secrets.mk" \
			"$key"
	fi

	local args=()
	if [[ -n $in_type ]]; then
		args+=(--input-type "$in_type")
	fi
	if [[ -n $out_type ]]; then
		args+=(--output-type "$out_type")
	fi
	if [[ -n $in_place ]]; then
		args+=(--in-place)
	elif [[ -n $out ]]; then
		args+=(--output "$out")
	fi
	if [[ $file = - ]]; then
		file=/dev/stdin
	fi
	(
		umask a=,u=rw
		if [[ -z $key ]]; then
			sops --config "$sops_config" --decrypt "${args[@]}" "$file"
		else
			SOPS_AGE_KEY=$(<"$key") sops --config "$sops_config" decrypt "${args[@]}" "$file"
		fi
	)
}

cmd_help_secrets_eval() {
	cat <<EOF
Usage: nixverse secrets eval [<option>...] <nix expression>

Evaluate a Nix expression, with these variables available:
  lib           nixpkgs lib
  my.lib        your custom lib
  my.inputs     flake inputs
  my.nodes      every host and group, by name: my.nodes.<name>
  my.nodesBy    hosts, groups, services and modules indexes: my.nodesBy.hosts,
                my.nodesBy.groups, my.nodesBy.services and my.nodesBy.modules
  my.secrets    all secrets

Options:
  -h, --help    show this help
EOF
}
cmd_secrets_eval() {
	local args
	args=$(getopt -n nixverse -o 'h' --long 'help' -- "$@")
	eval set -- "$args"
	unset args

	while true; do
		case $1 in
		-h | --help)
			cmd help eval
			return
			;;
		--)
			shift
			break
			;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
	done

	if [[ $# = 0 ]]; then
		cmd help secrets eval >&2
		return 1
	fi

	local expr
	expr=$1

	local flake
	flake=$(find_flake)

	local sops_config
	sops_config=$(find_sops_config "$flake")

	local nproc
	nproc=$(nproc)

	SOPS_CONFIG=$sops_config make -j $((nproc + 1)) -C "$flake" --silent \
		-f @out@/share/nixverse/Makefile \
		build/secrets.json

	local secrets_json
	secrets_json=$(json_to_nix_string <"$flake/build/secrets.json")

	eval_flake . <<EOF
let
  lib = flake.nixverse.inputs.nixpkgs-unstable.lib;
  my = {
    inherit (flake) lib;
    inherit (flake.nixverse) inputs nodes nodesBy;
    secrets = builtins.fromJSON $secrets_json;
  };
in
$expr
EOF
}

cmd_help_help() {
	cat <<EOF
Usage: nixverse help <command>

Show help for the command.
EOF
}

# shellcheck source=share/utils.sh
. @out@/share/nixverse/utils.sh

cmd '' "$@"
