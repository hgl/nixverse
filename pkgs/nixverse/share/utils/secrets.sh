# shellcheck shell=bash
# Functions for the secrets, sourced by utils.sh.

# encrypt_nodes_secrets FLAKE [NODE_NAME...] encrypts what secrets.yaml has for
# each host among NODE_NAME, or in the groups among them, or for every host if
# none is given, to its age key, as the secrets/default.yaml in its directory.
encrypt_nodes_secrets() {
	local flake=$1
	shift

	local sops_config secrets_json
	sops_config=$(find_sops_config "$flake")
	secrets_json=$(decrypt_secrets --flake "$flake" "$sops_config")

	local tmp
	tmp=$(
		umask a=,u=rw
		eval_flake --write "$flake" <<EOF
let
  inherit (flake.nixverse)
    lib
    getHostNames
    getSecrets
    getNodesSecrets
    ;
  names = lib.filter (name: name != "") (lib.splitString " " "$*");
  secrets = getSecrets (builtins.fromJSON $secrets_json);
in
getNodesSecrets secrets.config (
  if names == [ ] then
    secrets.nodeNames
  else
    lib.intersectLists (getHostNames names) secrets.nodeNames
)
EOF
	)
	# shellcheck disable=SC2064
	trap_add "rm -r '$tmp'" EXIT

	local dir
	for dir in "$tmp"/*/; do
		if [[ -d $dir ]]; then
			encrypt_node_secrets "$flake" "$sops_config" "$(basename "$dir")" \
				"$(<"$dir/dir")" "$dir/secrets.json"
		fi
	done
}

# encrypt_node_secrets FLAKE SOPS_CONFIG HOST_NAME DIR SECRETS_JSON encrypts the
# file SECRETS_JSON to the secrets/default.yaml of the host HOST_NAME, whose
# directory is DIR, unless that's what it already has.
encrypt_node_secrets() {
	local flake=$1
	local sops_config=$2
	local host_name=$3
	local dir=$4
	local public_file=$dir/secrets/default.yaml
	local secrets_json=$5

	local repo
	repo=$(node_private_dir "$flake")
	local file=$repo/$public_file
	if [[ $repo != "$flake" && -e $flake/$public_file ]]; then
		if [[ -e $file ]]; then
			echo >&2 "Both $public_file and private/$public_file exist, only one is allowed"
			return 1
		fi
		mkdir -p "${file%/*}"
		mv "$flake/$public_file" "$file"
	fi

	local recipient
	recipient=$(node_age_recipient "$flake" "$host_name")
	if [[ ! -e $recipient ]]; then
		artifacts_build "$flake" names "age-key-$host_name"
	fi

	# One that can't be decrypted was encrypted to another key.
	local key current
	key=$(node_age_key "$flake" "$dir")
	if [[ ! -e $file ]] ||
		! current=$(SOPS_AGE_KEY=$key sops --config "$sops_config" --decrypt --output-type json "$file" 2>/dev/null) ||
		[[ $(jq --sort-keys . <<<"$current") != "$(jq --sort-keys . "$secrets_json")" ]]; then
		echo >&2 "Encrypting the secrets of host $host_name"
		mkdir -p "${file%/*}"
		(
			umask a=,u=rw
			sops --config "$sops_config" --encrypt --input-type json --output-type yaml \
				--indent 2 --age "$(<"$recipient")" --output "$file" "$secrets_json"
		)
	fi
	# One that's only been moved isn't tracked yet either.
	if git -C "$repo" rev-parse --is-inside-work-tree >/dev/null; then
		git -C "$repo" add --intent-to-add --force "$public_file"
	fi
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

	sops --config "$sops_config" --decrypt --output-type json "$secrets_yaml" |
		json_to_nix_string
}
