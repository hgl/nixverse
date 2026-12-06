# shellcheck shell=bash
# Functions for the secrets, sourced by utils.sh.

build_secrets() {
	local flake=$1
	local sops_config=$2
	local secrets_yaml=$3
	local out=$4

	local secrets_json
	secrets_json=$(decrypt_secrets "$sops_config" "$secrets_yaml")
	local dir
	dir=$(
		umask a=,u=rw
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse) lib getSecrets;
  secrets = getSecrets (builtins.fromJSON $secrets_json);
in
{
  "secrets.json" = builtins.toJSON secrets.config;
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	mv "$dir/secrets.json" "$out"
}

build_node_secrets() {
	local flake=$1
	local sops_config=$2
	local secrets_yaml=$3
	local node_names=$4

	local secrets_json
	secrets_json=$(decrypt_secrets "$sops_config" "$secrets_yaml")
	local dir
	dir=$(
		umask a=,u=rw
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse) lib getSecrets getNodesSecrets;
  nodeNames = lib.splitString " " "$node_names";
  secrets = getSecrets (builtins.fromJSON $secrets_json);
in
{
  nodes = getNodesSecrets secrets.config nodeNames;
}
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$dir'" EXIT

	local f
	for f in "$dir"/nodes/*/secrets.json; do
		mv "$f" "build${f#"$dir"}"
	done
}

find_sops_config() {
	local flake=$1

	local sops_config=''
	if [[ -e $flake/.sops.yaml ]]; then
		sops_config=$flake/.sops.yaml
	fi
	if [[ -e $flake/private/.sops.yaml ]]; then
		if [[ -n $sops_config ]]; then
			echo >&2 "Both $flake/.sops.yaml and $flake/private/.sops.yaml exist, only one is allowed"
		fi
		sops_config=$flake/private/.sops.yaml
	fi
	if [[ -z $sops_config ]]; then
		echo >&2 "Missing the .sops.yaml file"
		return 1
	fi
	echo "$sops_config"
}

find_secrets_yaml() {
	local ignore_nonexist=''
	if [[ $1 == -i ]]; then
		ignore_nonexist=1
		shift
	fi
	local flake=$1

	local secrets_yaml=''
	if [[ -e $flake/secrets.yaml ]]; then
		secrets_yaml=$flake/secrets.yaml
	fi
	if [[ -e $flake/private/secrets.yaml ]]; then
		if [[ -n $secrets_yaml ]]; then
			echo >&2 "Both $secrets_yaml and $flake/private/secrets.yaml exist, only one is allowed"
			return 1
		fi
		secrets_yaml=$flake/private/secrets.yaml
	elif [[ -n $secrets_yaml && -d $flake/private ]]; then
		secrets_yaml=$flake/private/secrets.yaml
		mv "$flake/secrets.yaml" "$secrets_yaml"
		if git rev-parse --is-inside-work-tree >/dev/null; then
			git add --intent-to-add --force "$secrets_yaml"
		fi
	fi
	if [[ -z $ignore_nonexist && -z $secrets_yaml ]]; then
		echo >&2 "No secrets file exist, edit to create one"
		return 1
	fi
	echo "$secrets_yaml"
}

# Prints the decrypted secrets.yaml as a Nix string holding its JSON, to embed
# in a Nix expression as the argument of builtins.fromJSON.
decrypt_secrets() {
	local args
	args=$(getopt -n nixverse -o '' --long 'flake:' -- "$@")
	eval set -- "$args"
	unset args

	local flake=''
	while true; do
		case $1 in
		--flake)
			flake=$2
			shift 2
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

	local sops_config=$1
	local secrets_yaml=${2-}

	if [[ -z $secrets_yaml ]]; then
		secrets_yaml=$(find_secrets_yaml "$flake")
	fi

	# jq quotes the JSON as a JSON string, whose escapes Nix strings share,
	# leaving only the interpolations to escape.
	sops --config "$sops_config" --decrypt --output-type json "$secrets_yaml" |
		jq tojson |
		sed 's/\${/\\${/g'
}
