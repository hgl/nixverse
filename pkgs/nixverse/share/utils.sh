# shellcheck shell=bash
set -euo pipefail
# Make command substitutions exit on error too, which bash turns off in
# them by default.
shopt -s inherit_errexit

# shellcheck source=utils/secrets.sh
. "${BASH_SOURCE[0]%/*}/utils/secrets.sh"
# shellcheck source=utils/node.sh
. "${BASH_SOURCE[0]%/*}/utils/node.sh"
# shellcheck source=utils/fs.sh
. "${BASH_SOURCE[0]%/*}/utils/fs.sh"
# shellcheck source=utils/nix.sh
. "${BASH_SOURCE[0]%/*}/utils/nix.sh"
# shellcheck source=utils/deploy.sh
. "${BASH_SOURCE[0]%/*}/utils/deploy.sh"
# shellcheck source=utils/artifacts.sh
. "${BASH_SOURCE[0]%/*}/utils/artifacts.sh"

trap_add() {
	local cmd=$1
	shift
	local sig
	for sig; do
		cmd=$(
			# shellcheck disable=SC2329
			extract() { echo "${3-}"; }
			existing=$(trap -p "$sig")
			eval "extract $existing"
			echo "$cmd"
		)
		trap -- "$cmd" "$sig"
	done
}

make() {
	command make \
		--no-builtin-rules \
		--no-builtin-variables \
		--warn-undefined-variables \
		"$@"
}

cmd() {
	local cmd=cmd
	if [[ ${1-} = help ]]; then
		cmd+=_help
		shift
	fi
	case ${1-} in
	'')
		case ${2-} in
		'')
			if [[ $cmd = cmd_help ]]; then
				cmd_help ''
				return
			else
				cmd_help '' >&2
				return 1
			fi
			;;
		help)
			if [[ $cmd != cmd_help ]]; then
				shift 2
				cmd help '' "$@"
				return
			fi
			;;
		*)
			shift
			local args
			args=$(getopt -n nixverse -o '+h' --long 'help' -- "$@")
			eval set -- "$args"
			unset args

			while true; do
				case $1 in
				-h | --help)
					if [[ $cmd = cmd_help ]]; then
						cmd help '' help
					else
						cmd_help ''
					fi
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
			set -- '' "$@"
			;;
		esac
		;;
	*)
		case ${2-} in
		'')
			cmd help '' "$1" >&2
			return 1
			;;
		*)
			local first=$1
			shift

			local args
			args=$(getopt -n nixverse -o '+h' --long 'help' -- "$@")
			eval set -- "$args"
			unset args

			while true; do
				case $1 in
				-h | --help)
					cmd help '' "$first"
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
			set -- "$first" "$@"
			unset first
			;;
		esac
		;;
	esac
	cmd+=${1:+_$1}_$2
	if [[ $(type -t "$cmd") = function ]]; then
		shift 2
		set -- "$cmd" "$@"
		unset cmd
		"$@"
	else
		if [[ $cmd = cmd_help_* ]]; then
			cat >&2 <<-EOF
				Unknown help topic $2
				Run "nixverse help${1:+ $1}".
			EOF
		else
			cat >&2 <<-EOF
				Unknown command $2
				Use "nixverse help${1:+ $1}" to find out usage.
			EOF
		fi
		return 1
	fi
}
