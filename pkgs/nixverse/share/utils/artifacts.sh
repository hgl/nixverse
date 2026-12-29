# shellcheck shell=bash
# Functions for building artifacts (see lib/load/getUserArtifacts.nix), which
# building, deploying and installing nodes do first, sourced by utils.sh.
#
# Nix writes a makefile with a target for each artifact (mkArtifactsMakefile
# in output/artifacts.nix), whose recipe runs artifacts_process with what it
# knows about the artifact, and its commands in the environment. Make runs them
# in parallel, each once the artifacts it interpolates are done, and skips those
# whose dependency failed.
#
# An output is public, private, secret, local or fs (see artifacts_path for
# where each is kept). A secret one is encrypted to the master keys of the sops
# config, and again for each host using it, to only that host, since a sops file
# tells who else it's encrypted to. An fs one is copied to the hosts using it
# (see artifacts_copy_fs).
#
# An artifact is built when its outputs are missing, and rebuilt when
# its check phase fails, like a token that expired, or when it's stale: its
# build command or what it interpolates changed since it was built. A
# stale artifact with a secret output is only reported, since its outputs are
# still valid and rebuilding it replaces a secret, like a CA's key, which
# makes everything signed with it stale too; to replace it, remove the
# outputs directory in its results directory, which leaves which hosts use it.
# The same goes for one that has a secret but misses another output, like one
# just added to it, or a local one, which a new clone never has.
#
# Whether an artifact is up to date is decided by its build hash, recorded
# in its artifact.json: a hash of its build command, with store paths written
# without their hashes, and of the outputs it interpolates. An output is
# identified by the hash of its files, or for a secret, by a random id given
# each time it's built, so that no hash of a secret is committed.

# artifacts_build FLAKE names [NAME...] builds the artifacts named NAME, or in
# the groups named NAME, with what they interpolate, or every artifact if none is
# named. No host is looked at, so a secret that's built is encrypted to the hosts
# using it when they're built.
#
# artifacts_build FLAKE nodeNames NODE... builds every artifact, since a
# host can use any without it being known until its system is built, other than
# those with only fs outputs that no host among NODE, or in the groups among
# them, uses. The secrets the hosts use are encrypted to them, and the fs outputs
# they use are copied to where nodes get their files from.
artifacts_build() {
	local flake=$1
	local kind=$2 # which argument of mkArtifactsMakefile the rest is
	shift 2

	artifacts_guard "$flake"

	local tmp
	tmp=$(mktemp -d)
	# shellcheck disable=SC2064
	trap_add "rm -rf '$tmp'" EXIT

	local system
	system=$(nix config show system)
	eval_flake "$flake" >"$tmp/artifacts.mk" <<EOF
let
  inherit (flake.nixverse) lib mkArtifactsMakefile;
in
mkArtifactsMakefile {
  system = "$system";
  $kind = lib.filter (word: word != "") (lib.splitString " " "$*");
}
EOF

	local private=''
	if [[ -d $flake/private ]]; then
		private=private/
	fi
	# What the recipes make with mktemp is removed with TMPDIR.
	ARTIFACTS_FLAKE=$flake ARTIFACTS_PRIVATE_RESULTS=${private}artifacts/results TMPDIR=$tmp \
		make -j $(($(nproc) + 1)) --keep-going --output-sync=target --no-print-directory \
		-f "$tmp/artifacts.mk" all
}

# artifacts_gc FLAKE removes the outputs of the artifacts that aren't defined
# anymore, and the hosts' files of the secret outputs they don't use anymore.
# Every host is looked at.
artifacts_gc() {
	local flake=$1

	local system used
	system=$(nix config show system)
	used=$(eval_flake "$flake" <<<"flake.nixverse.getUsedArtifacts \"$system\"")

	local dir file artifact_name host_name output
	for dir in "$flake"/{,private/,build/}artifacts/results/*; do
		if [[ -d $dir && " $used " != *" ${dir##*/} "* ]]; then
			echo >&2 "Removing ${dir#"$flake/"}, whose artifact isn't defined"
			rm -rf "$dir"
		fi
	done
	for file in "$flake"/{,private/}artifacts/results/*/hosts/*/*; do
		if [[ ! -e $file ]]; then
			continue
		fi
		IFS=/ read -r artifact_name _ host_name output <<<"${file##*/artifacts/results/}"
		if [[ " $used " != *" $artifact_name:$output:$host_name "* ]]; then
			echo >&2 "Removing $output of artifact $artifact_name for host $host_name, which doesn't use it"
			rm "$file"
			rmdir --ignore-fail-on-non-empty -p "${file%/*}"
		fi
	done
	ARTIFACTS_FLAKE=$flake artifacts_stage
}

# artifacts_guard FLAKE refuses to go on if a file under a build directory is
# tracked by git, in the flake or its private directory.
artifacts_guard() {
	local flake=$1

	local repo tracked
	for repo in "$flake" "$flake/private"; do
		if [[ ! -e $repo/.git ]]; then
			continue
		fi
		tracked=$(git -C "$repo" ls-files -- ':(glob)build/**' ':(glob)**/build/**')
		if [[ -n $tracked ]]; then
			echo >&2 "Files under a build directory are tracked by git in $repo, which must never happen:"
			echo >&2 "$tracked"
			return 1
		fi
	done
}

# artifacts_path ARTIFACT_NAME OUTPUT KIND prints where an artifact's output is
# kept, relative to the flake. What's kept of it other than its public, local
# and fs outputs is in $ARTIFACTS_PRIVATE_RESULTS/ARTIFACT_NAME, which is in the
# private directory if there's one.
artifacts_path() {
	local artifact_name=$1
	local output=$2
	local kind=$3

	case $kind in
	public) echo "artifacts/results/$artifact_name/outputs/$output" ;;
	private | secret) echo "$ARTIFACTS_PRIVATE_RESULTS/$artifact_name/outputs/$output" ;;
	local | fs) echo "build/artifacts/results/$artifact_name/$output" ;;
	esac
}

# artifacts_record ARTIFACT_NAME OUTPUTS prints where an artifact's
# artifact.json is, relative to the flake: next to its outputs, as OUTPUT:KIND,
# that are committed, or if none is, with the rest.
artifacts_record() {
	local artifact_name=$1
	local outputs=$2

	if [[ "$outputs " = *:@(public|private|secret)\ * ]]; then
		echo "$ARTIFACTS_PRIVATE_RESULTS/$artifact_name/artifact.json"
	else
		echo "build/artifacts/results/$artifact_name/artifact.json"
	fi
}

# artifacts_stage stages the artifacts' outputs, so that Nix sees them, in the
# flake and its private directory, which can be a repository of its own.
artifacts_stage() {
	local dir
	for dir in "$ARTIFACTS_FLAKE"/{,private/}artifacts/results; do
		if [[ -d $dir ]]; then
			git -C "$dir" add --all .
		fi
	done
}

# artifacts_copy_fs HOST_NAME DIR USES copies the files of the fs outputs USES,
# as ARTIFACT_NAME/OUTPUT, to build/nodes/HOST_NAME/fs, from where they're
# copied to the host, in place of those it copied before. The directory DIR of
# the host, and those of the groups it's in, can have files for the host too.
artifacts_copy_fs() {
	local host_name=$1
	local dirs
	dirs=$(node_dirs "$2")
	local uses=$3

	local fs=$ARTIFACTS_FLAKE/build/nodes/$host_name/fs
	# The files copied before.
	local list=$ARTIFACTS_FLAKE/build/nodes/$host_name/artifact-files
	local file
	if [[ -e $list ]]; then
		while IFS= read -r file; do
			rm -f "$fs/$file"
			if [[ $file = */* && -d $fs/${file%/*} ]]; then
				(cd "$fs" && rmdir --ignore-fail-on-non-empty -p "${file%/*}")
			fi
		done <"$list"
		rm "$list"
	fi

	local use src dir own other
	for use in $uses; do
		src=$ARTIFACTS_FLAKE/$(artifacts_path "${use%/*}" "${use#*/}" fs)
		while IFS= read -r file; do
			other=''
			for dir in $dirs; do
				for own in {private/,}"$dir"/{secrets/,}fs; do
					if [[ -e $ARTIFACTS_FLAKE/$own/$file ]]; then
						other=$own
					fi
				done
			done
			if [[ -e $list ]] && grep -qxF "$file" "$list"; then
				other='another artifact'
			fi
			if [[ -n $other ]]; then
				echo >&2 "/$file on host $host_name comes from artifact ${use%/*}, but also from $other"
				return 1
			fi
			# The directories are made here, since the ones copied to the host
			# give its own their modes.
			mkdir -p "$(dirname "$fs/$file")"
			echo "$file" >>"$list"
			cp -pP "$src/$file" "$fs/$file"
		done < <(find "$src" ! -type d -printf '%P\n')
	done
}

# artifacts_process ARTIFACT_NAME --command-hash HASH --outputs OUTPUTS
#   --env ENV --inputs INPUTS [--deps DEPS] [--check-deps DEPS] [--hosts HOSTS]
# builds the artifact if it's missing or stale, and keeps the hosts its files go
# to up to date. Each recipe of the artifacts makefile runs it, with what
# artifacts_build exports, and the artifact's build command and check phase, as
# ARTIFACT_BUILD and ARTIFACT_CHECK, in the environment.
#
# HASH is the hash of its build command, OUTPUTS its outputs, as OUTPUT:KIND,
# ENV the programs its commands run with, and INPUTS what to build for them to
# run, ENV among them. DEPS are the outputs, as ARTIFACT_NAME:OUTPUT:KIND, a
# command interpolates, and HOSTS which of the hosts looked at use which of its
# secret outputs, as OUTPUT:HOST:DIR, DIR being the host's directory.
artifacts_process() {
	local artifact_name=$1
	shift
	local command_hash='' outputs='' env='' inputs='' deps='' check_deps='' hosts=''
	while (($#)); do
		case $1 in
		--command-hash) command_hash=$2 ;;
		--outputs) outputs=$2 ;;
		--env) env=$2 ;;
		--inputs) inputs=$2 ;;
		--deps) deps=$2 ;;
		--check-deps) check_deps=$2 ;;
		--hosts) hosts=$2 ;;
		*)
			echo >&2 "Unhandled flag $1"
			return 1
			;;
		esac
		shift 2
	done

	local flake=$ARTIFACTS_FLAKE
	local tmp
	local results_dir=$ARTIFACTS_PRIVATE_RESULTS/$artifact_name
	local dir=$flake/$results_dir
	local record
	record=$flake/$(artifacts_record "$artifact_name" "$outputs")

	local build_hash
	# shellcheck disable=SC2086
	build_hash=$(artifacts_build_hash "$command_hash" $deps) || {
		echo >&2 "$artifact_name: an artifact it interpolates hasn't been built"
		return 1
	}

	# Building it anew would replace its secrets.
	local other=artifacts/results/$artifact_name
	if [[ $record = "$dir"/* && ! -e $record && -e $flake/$other/artifact.json ]]; then
		echo >&2 "Artifact $artifact_name was built before there was a private directory, move what's in $other to $results_dir, other than its public outputs"
		return 1
	fi

	# The outputs that aren't there. One that was built as another kind, like a
	# secret committed in plaintext, is as good as missing.
	local state=fresh has_secret=false secret_built=false missing=()
	local entry output kind id id_type
	for entry in $outputs; do
		output=${entry%:*}
		kind=${entry#*:}
		id_type=sha256
		if [[ $kind = secret ]]; then
			has_secret=true
			id_type=id
		fi
		id=$(jq -r --arg o "$output" '.outputs[$o] // empty' "$record" 2>/dev/null) || id=''
		if [[ ! -e $flake/$(artifacts_path "$artifact_name" "$output" "$kind") || $id != "$id_type":* ]]; then
			missing+=("$output")
		elif [[ $kind = secret ]]; then
			secret_built=true
		fi
	done
	if [[ ${#missing[@]} != 0 ]]; then
		state=missing
	fi
	if [[ $state = fresh && $(jq -r .hash "$record") != "$build_hash" ]]; then
		state=stale
	fi
	if [[ $state = fresh && -n ${ARTIFACT_CHECK-} ]]; then
		# shellcheck disable=SC2086
		nix build --no-link $inputs || return
		tmp=$(mktemp -d) || return
		if ! artifacts_run "$artifact_name" check "$ARTIFACT_CHECK" "$env" "$outputs" "$check_deps" "$tmp" >&2; then
			state=invalid
		fi
	fi

	local kept="but has a secret output, so it's kept. To replace it, for every host using it, remove $results_dir/outputs"
	case $state in
	stale)
		if [[ $has_secret = true ]]; then
			echo >&2 "warning: artifact $artifact_name is stale, $kept"
			state=kept
		fi
		;;
	missing)
		if [[ $secret_built = true ]]; then
			echo >&2 "warning: artifact $artifact_name is missing ${missing[*]}, $kept"
			state=kept
		fi
		;;
	esac

	# Before building, since what's built is lost if it can't be encrypted.
	local recipients='' host_name host_dir recipient
	for entry in $hosts; do
		IFS=: read -r output host_name host_dir <<<"$entry"
		recipient=$(artifacts_recipient "$host_dir") || return
		recipients+=" $output:$host_name:$recipient"
	done

	case $state in
	fresh | kept)
		# The outputs stay as they are, but who uses them may have changed.
		artifacts_update_hosts "$artifact_name" "$recipients" || return
		;;
	*)
		echo >&2 "Building artifact $artifact_name"
		# shellcheck disable=SC2086
		nix build --no-link $inputs || return
		tmp=$(mktemp -d) || return
		artifacts_run "$artifact_name" build "$ARTIFACT_BUILD" "$env" "$outputs" "$deps" "$tmp" || return
		artifacts_store "$artifact_name" "$outputs" "$tmp" "$build_hash" "$recipients" || return
		;;
	esac
}

# artifacts_recipient DIR prints the age recipient of the host whose directory is
# DIR, from its SSH host public key.
artifacts_recipient() {
	local file
	for file in "$ARTIFACTS_FLAKE"/{private/,}"$1/fs/etc/ssh/ssh_host_ed25519_key.pub"; do
		if [[ -e $file ]]; then
			ssh-to-age -i "$file"
			return
		fi
	done
	echo >&2 "There's no SSH host public key in $1 to encrypt to"
	return 1
}

# artifacts_update_hosts ARTIFACT_NAME RECIPIENTS encrypts an artifact's secret
# outputs to the hosts in RECIPIENTS, as OUTPUT:HOST:RECIPIENT, leaving the
# files that are already encrypted to the host's current key.
artifacts_update_hosts() {
	local artifact_name=$1
	local recipients=$2

	local dir=$ARTIFACTS_FLAKE/$ARTIFACTS_PRIVATE_RESULTS/$artifact_name
	local entry output host_name file recipient
	# The path of each output, once it's been decrypted.
	local -A decrypted=()
	for entry in $recipients; do
		IFS=: read -r output host_name recipient <<<"$entry"
		file=$dir/hosts/$host_name/$output
		# One that couldn't be built, which has been warned about.
		if [[ ! -e $dir/outputs/$output ]]; then
			continue
		fi
		if [[ -e $file && $(jq -r '[.sops.age[]?.recipient] | join(" ")' "$file") = "$recipient" ]]; then
			continue
		fi
		echo >&2 "Encrypting $output of artifact $artifact_name to host $host_name"
		if [[ -z ${decrypted[$output]-} ]]; then
			decrypted[$output]=$(artifacts_load "$artifact_name" "$output" secret) || return
		fi
		mkdir -p "${file%/*}"
		artifacts_encrypt "${decrypted[$output]}" "$file" "$file" "$recipient" || return
	done
}

# artifacts_build_hash HASH DEP... prints the artifact's build hash, from the
# hash of its command and the recorded ids of the outputs DEP, as
# ARTIFACT_NAME:OUTPUT:KIND, it interpolates. It fails if one of them hasn't
# been built.
artifacts_build_hash() {
	local command_hash=$1
	shift

	local dep artifact_name output id
	{
		echo "$command_hash"
		for dep in $(printf '%s\n' "$@" | sort -u); do
			IFS=: read -r artifact_name output _ <<<"$dep"
			id=$(jq -r --arg o "$output" '.outputs[$o] // empty' "$ARTIFACTS_FLAKE/$ARTIFACTS_PRIVATE_RESULTS/$artifact_name/artifact.json" 2>/dev/null)
			if [[ -z $id ]]; then
				return 1
			fi
			echo "$artifact_name:$output=$id"
		done
	} | sha256sum | cut -d ' ' -f 1
}

# artifacts_run ARTIFACT_NAME build|check COMMAND ENV OUTPUTS DEPS DIR runs the
# artifact's build command, which creates its outputs under DIR/outputs, or its
# check phase, on its stored outputs, with the programs in ENV. DEPS are the
# outputs the command interpolates, and DIR is an empty directory. If an output
# can't be loaded, like when the master key isn't there, it exits instead of
# returning, so that it isn't taken as a failed check, which replaces the
# outputs.
artifacts_run() {
	local artifact_name=$1
	local mode=$2
	local command=$3
	local env=$4
	local outputs=$5
	local deps=$6
	local dir=$7

	mkdir "$dir/outputs" "$dir/work"

	local entry output kind path
	local vars=()
	for entry in $outputs; do
		output=${entry%:*}
		kind=${entry#*:}
		path=$dir/outputs/$output
		if [[ $mode = check ]]; then
			path=$(artifacts_load "$artifact_name" "$output" "$kind") || exit
		fi
		vars+=("$output=$path")
	done

	local dep dep_name
	for dep in $deps; do
		IFS=: read -r dep_name output kind <<<"$dep"
		path=$(artifacts_load "$dep_name" "$output" "$kind") || exit
		command=${command//"@$dep_name:$output@"/"$path"}
	done

	local status=0
	(
		cd "$dir/work"
		umask 077
		# The variables unset are for the recipe, or what make passes to a make
		# run by it. The outputs are only set for the command, since they can
		# have the name of any variable here.
		env -u ARTIFACT_BUILD -u ARTIFACT_CHECK -u MAKEFLAGS -u MFLAGS -u MAKELEVEL \
			"${vars[@]}" "PATH=$env/bin:$PATH" bash -euo pipefail -c "$command"
	) || status=$?

	if [[ $status != 0 && $mode = build ]]; then
		echo >&2 "The build command of artifact $artifact_name failed"
	fi
	return "$status"
}

# artifacts_load ARTIFACT_NAME OUTPUT KIND prints the path of an artifact's
# stored output, which isn't to be changed, or if it's secret, of a decrypted
# copy, which is removed when artifacts_build exits.
artifacts_load() {
	local artifact_name=$1
	local output=$2
	local kind=$3

	local path
	path=$ARTIFACTS_FLAKE/$(artifacts_path "$artifact_name" "$output" "$kind")
	if [[ $kind != secret ]]; then
		echo "$path"
		return
	fi
	local tmp
	tmp=$(mktemp -d) || return
	sops_artifact decrypt --output "$tmp/$output" "$path" || return
	echo "$tmp/$output"
}

# artifacts_store ARTIFACT_NAME OUTPUTS DIR HASH RECIPIENTS keeps the outputs a
# build created under DIR/outputs, in place of the artifact's previous ones, and
# records what they were built from. RECIPIENTS is which hosts each secret
# output is encrypted to, as OUTPUT:HOST:RECIPIENT. The other hosts' files are
# removed, since they have the previous secret, and are encrypted again when
# those hosts are built.
artifacts_store() {
	local artifact_name=$1
	local outputs=$2
	local dir=$3
	local build_hash=$4
	local recipients=$5

	# Everything that can fail comes before the previous outputs are removed.
	# What's to be stored is put under DIR/data first, by its path in the flake.
	local results_dir=$ARTIFACTS_PRIVATE_RESULTS/$artifact_name
	mkdir -p "$dir/data/$results_dir"
	local record
	record=$(jq -n --arg hash "$build_hash" '{hash: $hash, outputs: {}}')
	local entry output kind src path host_name recipient id
	for entry in $outputs; do
		output=${entry%:*}
		kind=${entry#*:}
		src=$dir/outputs/$output
		if [[ $kind = secret && -d $src ]]; then
			echo >&2 "The secret output $output of artifact $artifact_name must be a file, use an output for each file"
			return 1
		fi
		if [[ $kind = fs && ! -d $src ]]; then
			echo >&2 "The build command of artifact $artifact_name didn't create the directory \$$output, which must have files where they go on a node, like \$$output/etc/foo"
			return 1
		fi
		# Git doesn't keep empty directories, and a link's target may not be
		# there elsewhere.
		if [[ ! -e $src || -z $(find "$src" -type f -print -quit) ]]; then
			echo >&2 "The build command of artifact $artifact_name didn't create \$$output, which must be a file or a directory with files"
			return 1
		fi
		path=$(artifacts_path "$artifact_name" "$output" "$kind")
		mkdir -p "$dir/data/${path%/*}"
		if [[ $kind = secret ]]; then
			id=id:$(uuidgen | tr '[:upper:]' '[:lower:]')
			artifacts_encrypt "$src" "$dir/data/$path" "$ARTIFACTS_FLAKE/$path" || return
		else
			id=sha256:$(artifacts_output_hash "$src") || return
			mv "$src" "$dir/data/$path" || return
		fi
		record=$(jq --arg o "$output" --arg id "$id" '.outputs[$o] = $id' <<<"$record")
	done
	for entry in $recipients; do
		IFS=: read -r output host_name recipient <<<"$entry"
		path=$results_dir/hosts/$host_name/$output
		mkdir -p "$dir/data/${path%/*}"
		artifacts_encrypt "$dir/outputs/$output" "$dir/data/$path" "$ARTIFACTS_FLAKE/$path" "$recipient" || return
	done
	path=$dir/data/$(artifacts_record "$artifact_name" "$outputs")
	mkdir -p "${path%/*}"
	printf '%s\n' "$record" >"$path"

	# If artifact.json is with committed outputs, it's last, so that if this is
	# interrupted, the others aren't taken as up to date.
	for path in {build/,}"artifacts/results/$artifact_name" "$results_dir"; do
		mkdir -p "$dir/data/$path"
		artifacts_replace "$dir/data/$path" "$ARTIFACTS_FLAKE/$path" || return
	done
	rm -rf "$dir"
}

# artifacts_replace SRC DEST replaces the directory DEST with SRC, or removes it if
# SRC has no files.
artifacts_replace() {
	local src=$1
	local dest=$2

	rm -rf "$dest"
	if [[ -n $(find "$src" -type f -print -quit) ]]; then
		mkdir -p "${dest%/*}"
		cp -R "$src" "$dest"
	fi
}

# artifacts_encrypt SRC DEST PATH [RECIPIENT] encrypts the file SRC to DEST, to
# only the age recipient RECIPIENT, or without one, to the master keys the sops
# config has for PATH, where it'll be kept.
artifacts_encrypt() {
	sops_artifact encrypt --filename-override "$3" ${4:+--age "$4"} --output "$2" "$1"
}

# sops_artifact COMMAND ARG... runs sops on a secret output of an artifact,
# which is in sops' binary format whatever its name.
sops_artifact() {
	local command=$1
	shift
	(
		umask 077
		sops --config "$(find_sops_config "$ARTIFACTS_FLAKE")" "$command" \
			--input-type binary --output-type binary "$@"
	)
}

# artifacts_output_hash PATH prints a hash of a file's contents, or of the files under a
# directory: their paths and contents.
artifacts_output_hash() {
	if [[ -f $1 ]]; then
		sha256sum <"$1" | cut -d ' ' -f 1
		return
	fi
	(
		cd "$1" || return
		find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum | cut -d ' ' -f 1
	)
}
