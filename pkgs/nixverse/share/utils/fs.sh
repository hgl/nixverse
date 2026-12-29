# shellcheck shell=bash
# Functions for the files copied to nodes, sourced by utils.sh.

# node_files HOST_NAME DIR USES puts the files copied to a host in
# build/nodes/HOST_NAME/fs, in place of what it had: those in the fs and
# secrets/fs directories of the host's directory DIR, and of the groups it's in,
# the closest winning, and those of the artifacts' *fs outputs USES, as
# ARTIFACT_NAME/OUTPUT:KIND, which aren't among them.
node_files() {
	local host_name=$1
	local node_dirs
	node_dirs=$(node_dirs "$2")
	local uses=$3

	local flake=$ARTIFACTS_FLAKE
	local fs=$flake/build/nodes/$host_name/fs
	rm -rf "$fs"

	local key
	key=$(node_age_key "$flake" "$2")

	local dir src_dir repo src file
	for dir in $node_dirs; do
		for src_dir in {private/,}"$dir"/{secrets/fs,fs}; do
			if [[ ! -d $flake/$src_dir ]]; then
				continue
			fi
			repo=$flake
			if [[ $src_dir = private/* ]]; then
				repo=$flake/private
			fi
			while IFS= read -r -d '' src; do
				file=$fs/${src#"${src_dir#private/}/"}
				src=$repo/$src
				# Git still lists one that's been removed.
				if [[ -e $file || ! -e $src ]]; then
					continue
				fi
				mkdir -p "${file%/*}"
				if [[ $src_dir = */secrets/fs ]]; then
					node_decrypt "$key" "$src" "$file"
					# So that it's only copied to the host when it changes.
					touch -r "$src" "$file"
				else
					cp -p "$src" "$file"
				fi
			done < <(git -C "$repo" ls-files -z "${src_dir#private/}")
		done
	done

	local use kind
	for use in $uses; do
		kind=${use#*:}
		use=${use%:*}
		src_dir=$flake/$(artifacts_path "${use%/*}" "${use#*/}" "$kind")
		while IFS= read -r -d '' src; do
			file=$fs/$src
			if [[ -e $file ]]; then
				echo >&2 "/$src on host $host_name comes from artifact ${use%/*}, but also from its fs or secrets/fs directory, or another artifact"
				return 1
			fi
			# The directories are made here, since the ones copied to the host
			# give its own their modes.
			mkdir -p "${file%/*}"
			if [[ $kind = secret-fs ]]; then
				node_decrypt "$key" "$src_dir/$src" "$file"
				touch -r "$src_dir/$src" "$file"
			else
				cp -pP "$src_dir/$src" "$file"
			fi
		done < <(find "$src_dir" ! -type d -printf '%P\0')
	done
}

# rsync_fs ADDR DIR copies DIR onto the root filesystem of ADDR, or of this
# machine if ADDR is empty.
rsync_fs() {
	local addr=$1
	local dir=$2

	if [[ ! -d $dir ]]; then
		return
	fi

	local empty
	empty=$(find "$dir" -prune -empty -printf 1)
	if [[ -n $empty ]]; then
		return
	fi

	rsync --recursive --links --perms --times \
		"$dir/" "${addr:+$addr:}/"
}

# tmpfiles_fs ADDR DIR applies, on ADDR or on this machine if ADDR is empty,
# the tmpfiles rules that cover the paths rsync_fs copied from DIR, so they get
# the owners and modes the configuration declares rather than rsync's. Run it
# after activating, when the rules and the users they name are those of the
# new system.
#
# A rule covers a copied path if it's for that path, or if it's recursive (Z
# or A) and for one of its parent directories.
tmpfiles_fs() {
	local addr=$1
	local dir=$2

	if [[ ! -d $dir ]]; then
		return
	fi

	# "copied PATH" for each copied path, "parent PATH" for each of their
	# parent directories.
	local paths
	paths=$(
		find "$dir" -mindepth 1 -printf '/%P\n' |
			while IFS= read -r path; do
				printf 'copied %s\n' "$path"
				path=$(dirname "$path")
				while [[ $path != / ]]; do
					printf 'parent %s\n' "$path"
					path=$(dirname "$path")
				done
			done |
			sort -u
	)
	if [[ -z $paths ]]; then
		return
	fi

	# The rules come from the node. Only the covering rules are passed to
	# systemd-tmpfiles, since --prefix would also select every rule under a
	# parent directory.
	local script
	script=$(
		cat <<'EOF'
set -eu
paths=$(mktemp)
rules=$(mktemp)
trap 'rm -f "$paths" "$rules"' EXIT
cat >"$paths" <<'PATHS'
EOF
		printf '%s\nPATHS\n' "$paths"
		cat <<'EOF'
systemd-tmpfiles --cat-config | awk '
	NR == FNR { kinds[$2] = kinds[$2] " " $1; next }
	$1 !~ /^#/ && ($2 in kinds) && (kinds[$2] ~ / copied/ || $1 ~ /^[ZA]/)
' "$paths" - >"$rules"
if [ -s "$rules" ]; then
	systemd-tmpfiles --create - <"$rules"
fi
EOF
	)
	if [[ -n $addr ]]; then
		ssh "$addr" sh -s <<<"$script"
	else
		sh -s <<<"$script"
	fi
}
