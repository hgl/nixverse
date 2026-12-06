# shellcheck shell=bash
# Functions for nix and the flake, sourced by utils.sh.

nix() {
	command nix --extra-experimental-features 'nix-command flakes' "$@"
}

# json_to_nix_string prints the JSON on stdin as a Nix string holding it, to
# embed in a Nix expression as the argument of builtins.fromJSON.
json_to_nix_string() {
	# jq quotes the JSON as a JSON string, whose escapes Nix strings share,
	# leaving only the interpolations to escape.
	jq tojson | sed 's/\${/\\${/g'
}

eval_flake() {
	local args
	args=$(getopt -o '' --long 'write' -- "$@")
	eval set -- "$args"

	local write=''
	while true; do
		case $1 in
		--write)
			write=1
			shift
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

	args=()
	if [[ -z $write ]]; then
		args+=(--raw)
	else
		local dir
		dir=${TMPDIR:-/tmp}
		if [[ $dir = */ ]]; then
			dir+=$(uuidgen)
		else
			dir+=/$(uuidgen)
		fi
		args+=(--write-to "$dir")
	fi

	local flake=$1
	local expr
	expr=$(
		cat <<EOF
flake:
assert if flake ? nixverse then
  true
else
  throw "Not inside a flake with nixverse loaded";
$(cat)
EOF
	)
	shift

	nix eval \
		--no-warn-dirty \
		--apply "$expr" \
		--show-trace \
		"${args[@]}" \
		"$flake?submodules=1#."

	if [[ -n $write ]]; then
		echo "$dir"
	fi
}

find_flake() {
	if [[ -n ${FLAKE-} ]]; then
		if [[ ! -e $FLAKE/flake.nix ]]; then
			echo >&2 "FLAKE is not a flake directory: $FLAKE"
			return 1
		fi
		flake=$FLAKE
		return
	fi
	flake=$PWD
	while true; do
		if [[ -e $flake/flake.nix ]]; then
			echo "$flake"
			return
		fi
		if [[ $flake = / ]]; then
			echo >&2 "not in a flake directory: $PWD"
			return 1
		fi
		flake=$(dirname "$flake")
	done
}
