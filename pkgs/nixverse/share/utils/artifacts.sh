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
# An output is public, private, secret, build, build-fs, fs, private-fs or
# secret-fs (see artifacts_path for where each is kept). A secret one is encrypted
# to the master keys of the sops config, and again for each host using it, to only
# that host, since a sops file tells who else it's encrypted to. The files of a
# *fs one are copied to the hosts using it (see node_files). If the artifact is
# for one host, they're kept among the host's own, and those of a secret-fs one
# are encrypted to the host. Only those of its age key, and of an artifact that
# isn't for one host, are encrypted to the master keys.
#
# An artifact is built when its outputs are missing, and rebuilt when
# its check phase fails, like a token that expired, or when it's stale: its
# build command or what it interpolates changed since it was built. A
# stale artifact with a secret output is only reported, since its outputs are
# still valid and rebuilding it replaces a secret, like a CA's key, which
# makes everything signed with it stale too; to replace it, remove the
# outputs directory in its results directory, which leaves which hosts use it, or
# the files of its secret-fs outputs.
# The same goes for one that has a secret but misses another output, like one
# just added to it, or a build one, which a new clone never has.
#
# Whether an artifact is up to date is decided by its build hash, recorded
# in its artifact.json: a hash of its build command, with store paths written
# without their hashes, and of the outputs it interpolates. An output is
# identified by the hash of its files, or for a secret, by a random id given
# each time it's built, so that no hash of a secret is committed.

# The directory of the host each artifact is for, by the artifact's name, which
# recipes set for those they use. The others are shared by the hosts.
declare -A artifact_host_dirs=()

# artifacts_build FLAKE names [NAME...] builds the artifacts named NAME, or in
# the groups named NAME, with what they interpolate, or if none is named, every
# artifact other than those for one host with a *fs output. No host is looked at,
# so a secret that's built is encrypted to the hosts using it when they're built.
#
# artifacts_build FLAKE nodeNames NODE_NAME... builds every artifact, since a host
# can use any without it being known until its system is built, other than those
# with only *fs outputs, or for one host and with any, that no host among
# NODE_NAME, or in the groups among them, uses. The secrets the hosts use are
# encrypted to them, and the *fs outputs they use are copied to where nodes get
# their files from.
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
			artifacts_root_files "$dir/artifact.json" | while IFS= read -r file; do
				rm -f "$flake/$file"
			done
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

# artifacts_root_files RECORD [OUTPUT] prints the files of the fs, private-fs and
# secret-fs outputs, or of only OUTPUT, that RECORD, an artifact's artifact.json,
# has, relative to the flake.
artifacts_root_files() {
	if [[ -e $1 ]]; then
		jq -r --arg o "${2-}" \
			'.files // {} | to_entries[] | select($o == "" or .key == $o) | .value[]' "$1"
	fi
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
# kept, relative to the flake. What's kept of it other than its public, build
# and *fs outputs is in $ARTIFACTS_PRIVATE_RESULTS/ARTIFACT_NAME, which is in the
# private directory if there's one. For an artifact for one host, the files of an
# fs, private-fs or secret-fs output are among the host's own in what's printed,
# so artifact.json has which they are.
artifacts_path() {
	local artifact_name=$1
	local output=$2
	local kind=$3

	local host_dir=${artifact_host_dirs[$artifact_name]-}
	if [[ -n $host_dir ]]; then
		case $kind in
		fs)
			echo "$host_dir/fs"
			return
			;;
		private-fs)
			echo "${ARTIFACTS_PRIVATE_RESULTS%artifacts/results}$host_dir/fs"
			return
			;;
		secret-fs)
			echo "${ARTIFACTS_PRIVATE_RESULTS%artifacts/results}$host_dir/secrets/fs"
			return
			;;
		esac
	fi
	case $kind in
	public | fs) echo "artifacts/results/$artifact_name/outputs/$output" ;;
	private | private-fs | secret | secret-fs) echo "$ARTIFACTS_PRIVATE_RESULTS/$artifact_name/outputs/$output" ;;
	build | build-fs) echo "build/artifacts/results/$artifact_name/$output" ;;
	esac
}

# artifacts_record ARTIFACT_NAME OUTPUTS prints where an artifact's
# artifact.json is, relative to the flake: next to its outputs, as OUTPUT:KIND,
# that are committed, or if none is, with the rest.
artifacts_record() {
	local artifact_name=$1
	local outputs=$2

	if [[ "$outputs " = *:@(public|private|secret|fs|private-fs|secret-fs)\ * ]]; then
		echo "$ARTIFACTS_PRIVATE_RESULTS/$artifact_name/artifact.json"
	else
		echo "build/artifacts/results/$artifact_name/artifact.json"
	fi
}

# artifacts_stage stages the artifacts' outputs, so that Nix sees them, in the
# flake and its private directory, which can be a repository of its own.
artifacts_stage() {
	# The files among a host's that the records changed since they were last
	# staged had, some of which may have been removed.
	local private_dir record file previous=''
	private_dir=$(node_private_dir "$ARTIFACTS_FLAKE")
	while IFS= read -r record; do
		previous+=$(artifacts_root_files <(git -C "$private_dir" show ":./$record"))$'\n'
	done < <(git -C "$private_dir" diff --name-only --relative -- 'artifacts/results/*/artifact.json')

	local dir
	for dir in "$ARTIFACTS_FLAKE"/{,private/}artifacts/results; do
		if [[ -d $dir ]]; then
			git -C "$dir" add --all .
		fi
	done
	local repo
	for file in $previous; do
		repo=$ARTIFACTS_FLAKE
		if [[ $file = private/* ]]; then
			repo+=/private
		fi
		if [[ ! -e $ARTIFACTS_FLAKE/$file ]]; then
			git -C "$repo" rm --cached --quiet --ignore-unmatch "${file#private/}"
		fi
	done
	for record in "$private_dir"/artifacts/results/*/artifact.json; do
		artifacts_root_files "$record" | while IFS= read -r file; do
			repo=$ARTIFACTS_FLAKE
			if [[ $file = private/* ]]; then
				repo+=/private
			fi
			if [[ -e $ARTIFACTS_FLAKE/$file ]]; then
				git -C "$repo" add --force "${file#private/}"
			fi
		done
	done
}

# artifacts_process ARTIFACT_NAME --command-hash HASH --outputs OUTPUTS
#   --env ENV --inputs INPUTS [--deps DEPS] [--check-deps DEPS]
#   [--host-name HOST_NAME] [--hosts HOSTS]
# builds the artifact if it's missing or stale, and keeps the hosts its files go
# to up to date. Each recipe of the artifacts makefile runs it, with what
# artifacts_build exports, and the artifact's build command and check phase, as
# ARTIFACT_BUILD and ARTIFACT_CHECK, in the environment, and the directory of the
# host it, or an artifact it interpolates, is for in artifact_host_dirs, by the
# artifact's name.
#
# HASH is the hash of its build command, OUTPUTS its outputs, as OUTPUT:KIND, ENV
# the programs its commands run with, and INPUTS what to build for them to run,
# ENV among them. DEPS are the outputs, as ARTIFACT_NAME:OUTPUT:KIND, a command
# interpolates, HOST_NAME the one it's for, if it's for only one, and HOSTS which
# of the hosts looked at use which of its secret outputs, as OUTPUT:HOST_NAME.
artifacts_process() {
	local artifact_name=$1
	shift
	local command_hash='' outputs='' env='' inputs='' deps='' check_deps='' hosts=''
	local host_name=''
	while (($#)); do
		case $1 in
		--command-hash) command_hash=$2 ;;
		--outputs) outputs=$2 ;;
		--env) env=$2 ;;
		--inputs) inputs=$2 ;;
		--deps) deps=$2 ;;
		--check-deps) check_deps=$2 ;;
		--host-name) host_name=$2 ;;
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
	local entry output kind id id_type path file
	# What to remove to have it built anew.
	local secrets=''
	for entry in $outputs; do
		output=${entry%:*}
		kind=${entry#*:}
		path=$(artifacts_path "$artifact_name" "$output" "$kind")
		id_type=sha256
		if [[ $kind = secret || $kind = secret-fs ]]; then
			has_secret=true
			id_type=id
		fi
		if [[ $kind = secret && $secrets != *" $results_dir/outputs"* ]]; then
			secrets+=" and $results_dir/outputs"
		fi
		id=$(jq -r --arg o "$output" '.outputs[$o] // empty' "$record" 2>/dev/null) || id=''
		if [[ $kind = @(fs|private-fs|secret-fs) ]]; then
			while IFS= read -r file; do
				if [[ $kind = secret-fs ]]; then
					secrets+=" and $file"
				fi
				# It's elsewhere if it was built as another kind.
				if [[ $file != "$path"/* || ! -e $flake/$file ]]; then
					id=''
				fi
			done < <(artifacts_root_files "$record" "$output")
		fi
		if [[ ! -e $flake/$path || $id != "$id_type":* ]]; then
			missing+=("$output")
		elif [[ $id_type = id ]]; then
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
		if ! artifacts_run "$artifact_name" check "$ARTIFACT_CHECK" "$env" "$outputs" "$check_deps" "$tmp" "$host_name" >&2; then
			state=invalid
		fi
	fi

	local kept="but has a secret output, so it's kept. To replace it, for every host using it, remove${secrets#" and"}"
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
	local recipients='' using_host_name recipient
	for entry in $hosts; do
		IFS=: read -r output using_host_name <<<"$entry"
		recipient=$(artifacts_recipient "$using_host_name") || return
		recipients+=" $output:$using_host_name:$recipient"
	done
	# Its secret-fs outputs are encrypted to the host it's for, other than that
	# host's key itself.
	local secret_fs_recipient=''
	if [[ -n $host_name && $artifact_name != "age-key-$host_name" && "$outputs " = *:secret-fs\ * ]]; then
		secret_fs_recipient=$(artifacts_recipient "$host_name") || return
	fi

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
		artifacts_run "$artifact_name" build "$ARTIFACT_BUILD" "$env" "$outputs" "$deps" "$tmp" "$host_name" || return
		artifacts_store "$artifact_name" "$outputs" "$tmp" "$build_hash" "$recipients" "$secret_fs_recipient" || return
		;;
	esac
}

# artifacts_recipient HOST_NAME prints the age recipient of the host HOST_NAME,
# from the artifact with its key, which is built before those encrypted to it.
artifacts_recipient() {
	local file
	file=$(node_age_recipient "$ARTIFACTS_FLAKE" "$1")
	if [[ ! -e $file ]]; then
		echo >&2 "Host $1 has no age key to encrypt to"
		return 1
	fi
	cat "$file"
}

# artifacts_update_hosts ARTIFACT_NAME RECIPIENTS encrypts an artifact's secret
# outputs to the hosts in RECIPIENTS, as OUTPUT:HOST_NAME:RECIPIENT, leaving the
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

# artifacts_run ARTIFACT_NAME build|check COMMAND ENV OUTPUTS DEPS DIR HOST_NAME
# runs the artifact's build command, which creates its outputs under DIR/outputs,
# or its check phase, on its stored outputs, with the programs in ENV. DEPS are
# the outputs the command interpolates, DIR is an empty directory, and HOST_NAME,
# which the command gets as hostName, is the one the artifact is for, if any. If
# an output can't be loaded, like when the master key isn't there, it exits
# instead of returning, so that it isn't taken as a failed check, which replaces
# the outputs.
artifacts_run() {
	local artifact_name=$1
	local mode=$2
	local command=$3
	local env=$4
	local outputs=$5
	local deps=$6
	local dir=$7
	local host_name=$8

	mkdir "$dir/outputs" "$dir/work"

	local entry output kind path
	local vars=(${host_name:+"hostName=$host_name"})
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

	local path path_in_flake
	path_in_flake=$(artifacts_path "$artifact_name" "$output" "$kind")
	path=$ARTIFACTS_FLAKE/$path_in_flake
	if [[ $kind != @(secret|fs|private-fs|secret-fs) ]]; then
		echo "$path"
		return
	fi
	local tmp
	tmp=$(mktemp -d) || return
	if [[ $kind = @(fs|private-fs|secret-fs) ]]; then
		local file key='' host_dir=${artifact_host_dirs[$artifact_name]-}
		if [[ -n $host_dir ]]; then
			key=$(node_age_key "$ARTIFACTS_FLAKE" "$host_dir") || return
		fi
		while IFS= read -r file; do
			file=${file#"$path_in_flake/"}
			mkdir -p "$(dirname "$tmp/$file")"
			if [[ $kind = secret-fs ]]; then
				node_decrypt "$key" "$path/$file" "$tmp/$file" || return
			else
				cp "$path/$file" "$tmp/$file" || return
			fi
		done < <(artifacts_root_files "$ARTIFACTS_FLAKE/$ARTIFACTS_PRIVATE_RESULTS/$artifact_name/artifact.json" "$output")
		echo "$tmp"
		return
	fi
	sops_artifact decrypt --output "$tmp/$output" "$path" || return
	echo "$tmp/$output"
}

# artifacts_store ARTIFACT_NAME OUTPUTS DIR HASH RECIPIENTS keeps the outputs a
# build created under DIR/outputs, in place of the artifact's previous ones, and
# records what they were built from. RECIPIENTS is which hosts each secret output
# is encrypted to, as OUTPUT:HOST_NAME:RECIPIENT. The other hosts' files are
# removed, since they have the previous secret, and are encrypted again when those
# hosts are built.
artifacts_store() {
	local artifact_name=$1
	local outputs=$2
	local dir=$3
	local build_hash=$4
	local recipients=$5
	local secret_fs_recipient=$6

	# Everything that can fail comes before the previous outputs are removed.
	# What's to be stored is put under DIR/data first, by its path in the flake.
	local results_dir=$ARTIFACTS_PRIVATE_RESULTS/$artifact_name
	mkdir -p "$dir/data/$results_dir"
	local record
	record=$(jq -n --arg hash "$build_hash" '{hash: $hash, outputs: {}}')
	# The files of the previous fs, private-fs and secret-fs outputs.
	local previous
	previous=$(artifacts_root_files "$ARTIFACTS_FLAKE/$results_dir/artifact.json")
	local entry output kind src path host_name recipient id file files mode roots=()
	for entry in $outputs; do
		output=${entry%:*}
		kind=${entry#*:}
		src=$dir/outputs/$output
		if [[ $kind = secret && -d $src ]]; then
			echo >&2 "The secret output $output of artifact $artifact_name must be a file, use an output for each file"
			return 1
		fi
		if [[ $kind = *fs && ! -d $src ]]; then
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
		elif [[ $kind = @(fs|private-fs|secret-fs) ]]; then
			if [[ $kind = secret-fs ]]; then
				id=id:$(uuidgen | tr '[:upper:]' '[:lower:]')
			else
				id=sha256:$(artifacts_output_hash "$src") || return
			fi
			roots+=("$path")
			files=''
			while IFS= read -r -d '' file; do
				if [[ ! -f $src/$file || -L $src/$file || $file = *[[:space:]]* ]]; then
					echo >&2 "\$$output/$file, which the build command of artifact $artifact_name created, must be a file without spaces in its path, since it's committed"
					return 1
				fi
				if [[ -e $dir/data/$path/$file ]]; then
					echo >&2 "Two outputs of artifact $artifact_name create $path/$file"
					return 1
				fi
				if [[ -e $ARTIFACTS_FLAKE/$path/$file && $'\n'$previous$'\n' != *$'\n'"$path/$file"$'\n'* ]]; then
					echo >&2 "Artifact $artifact_name creates $path/$file, which exists but isn't from it"
					return 1
				fi
				mkdir -p "$(dirname "$dir/data/$path/$file")"
				if [[ $kind = secret-fs ]]; then
					# In the format of its name, which is how it's decrypted.
					(
						umask 077
						sops --config "$(find_sops_config "$ARTIFACTS_FLAKE")" --encrypt ${secret_fs_recipient:+--age "$secret_fs_recipient"} --filename-override "$ARTIFACTS_FLAKE/$path/$file" \
							--output "$dir/data/$path/$file" "$src/$file"
					) || return
				else
					# The modes git keeps.
					mode=644
					if [[ -x $src/$file ]]; then
						mode=755
					fi
					install -m "$mode" "$src/$file" "$dir/data/$path/$file" || return
				fi
				files+=" $path/$file"
			done < <(find "$src" ! -type d -printf '%P\0')
			record=$(jq --arg o "$output" --arg files "$files" '.files[$o] = ($files | split(" ") | map(select(. != "")))' <<<"$record")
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

	# If this is interrupted, the outputs aren't taken as up to date: artifact.json
	# is the last of the committed ones, and the files put among a host's, which
	# aren't with it, are missing until the end.
	for file in $previous; do
		rm -f "$ARTIFACTS_FLAKE/$file"
	done
	for path in {build/,}"artifacts/results/$artifact_name" "$results_dir"; do
		mkdir -p "$dir/data/$path"
		artifacts_replace "$dir/data/$path" "$ARTIFACTS_FLAKE/$path" || return
	done
	for path in "${roots[@]}"; do
		mkdir -p "$ARTIFACTS_FLAKE/$path"
		cp -R "$dir/data/$path/." "$ARTIFACTS_FLAKE/$path/" || return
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
