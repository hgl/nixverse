# shellcheck shell=bash
# Functions for nodes, sourced by utils.sh.

# node_dirs DIR prints the directory DIR of a node and those of the groups it's
# in, the closest first, which is the order they override each other in. Groups
# keep their nodes in their own nodes directory.
node_dirs() {
	local dir=$1
	echo "$dir"
	while [[ $dir = */nodes/* ]]; do
		dir=${dir%/nodes/*}
		echo "$dir"
	done
}

# node_private_dir FLAKE prints the directory of the flake with what isn't
# public: its private directory if there's one, or the flake.
node_private_dir() {
	if [[ -d $1/private ]]; then
		echo "$1/private"
	else
		echo "$1"
	fi
}

# The age key of each host is an artifact (see lib/load/artifacts/host-keys.nix).

# node_age_recipient FLAKE HOST_NAME prints the path of the file with the
# recipient of the age key of the host HOST_NAME.
node_age_recipient() {
	echo "$(node_private_dir "$1")/artifacts/results/age-key-$2/outputs/recipient"
}

# node_age_key FLAKE DIR prints the age key of the host whose directory is DIR,
# or nothing if it has none.
node_age_key() {
	local file
	file=$(node_private_dir "$1")/$2/secrets/fs/etc/sops/age/key.txt
	if [[ -e $file ]]; then
		sops --config "$(find_sops_config "$1")" --decrypt "$file"
	fi
}

# node_decrypt KEY SRC DEST decrypts a file encrypted to either a host's age key,
# KEY, which is empty if it has none, or the master keys. Sops tries both.
node_decrypt() {
	(
		umask 077
		if [[ -n $1 ]]; then
			export SOPS_AGE_KEY=$1
		fi
		sops --decrypt --output "$3" "$2"
	)
}
