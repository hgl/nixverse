# shellcheck shell=bash
# Functions for the files copied to nodes, sourced by utils.sh.

fs_makefile() {
	local node_name node_dir group_names group_name entries entry dir fs_dir \
		src out ssh_host_key files secrets subdirs subdir
	declare -A files secrets subdirs
	while IFS=, read -r node_name node_dir group_names; do
		entries=("$node_dir")
		for group_name in $group_names; do
			entries+=("nodes/$group_name/common")
		done

		files=()
		secrets=()
		subdirs=()
		for entry in "${entries[@]}"; do
			read -r dir <<<"$entry"
			for fs_dir in "private/$dir/secrets/fs" "$dir/secrets/fs"; do
				if [[ ! -d "$fs_dir" ]]; then
					continue
				fi
				while read -r src; do
					out=build/nodes/$node_name/fs${src#"$fs_dir"}
					ssh_host_key=build/nodes/$node_name/fs/etc/ssh/ssh_host_ed25519_key
					if [[ $out = "$ssh_host_key" ]]; then
						continue
					fi
					if [[ -z ${secrets[$out]-} ]]; then
						secrets[$out]=$src
						echo "nodes/$node_name: $out"
						subdir=$(dirname "$out")
						if [[ $subdir != build/nodes/$node_name/fs/etc/ssh ]]; then
							subdirs[$subdir]=1
						fi
						echo "$out: $src build/nodes/$node_name/age.key | $subdir"
						echo -e '\tumask a=,u=rw'
						# shellcheck disable=SC2016
						echo -e '\tSOPS_AGE_KEY=$$(< $(word 2,$^)) sops --config "$$SOPS_CONFIG" --decrypt --output $@ $<'
					fi
				done < <(
					if [[ $fs_dir = private/* ]]; then
						git -C private ls-files "${fs_dir#private/}" | sed 's,^,private/,'
					else
						git ls-files "$fs_dir"
					fi
				)
			done
			for fs_dir in "private/$dir/fs" "$dir/fs"; do
				if [[ ! -d "$fs_dir" ]]; then
					continue
				fi
				while read -r src; do
					out=build/nodes/$node_name/fs${src#"$fs_dir"}
					if [[ -z ${secrets[$out]-} && -z ${files[$out]-} ]]; then
						files[$out]=$src
						subdir=$(dirname "$out")
						if [[ $subdir != build/nodes/$node_name/fs/etc/ssh ]]; then
							subdirs[$subdir]=1
						fi
						echo "nodes/$node_name: $out"
						echo "$out: $src | $subdir"
						echo -e '\tcp -p $< $@'
					fi
				done < <(
					if [[ $fs_dir = private/* ]]; then
						git -C private ls-files "${fs_dir#private/}" |
							sed 's,^,private/,'
					else
						git ls-files "$fs_dir"
					fi
				)
			done
		done
		for subdir in "${!subdirs[@]}"; do
			echo "$subdir:"
			echo -e '\tmkdir -p $@'
		done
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
