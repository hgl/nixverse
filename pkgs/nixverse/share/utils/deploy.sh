# shellcheck shell=bash
# Functions for confirming a deploy, sourced by utils.sh.

# start_revert_timer ADDR SUDO TIMEOUT [SSH_ARG...] starts a unit on ADDR
# that, once the active system changes, waits TIMEOUT seconds and switches back
# to the system active now, unless confirm_deploy reaches ADDR first. SUDO is
# "sudo" or empty.
#
# Whichever of them creates /run/nixverse-revert.decided first decides: the
# unit switches back only if it does, and confirm_deploy only succeeds if it
# does, so a node that's already switching back is never taken as confirmed.
start_revert_timer() {
	local addr=$1
	local sudo=$2
	local timeout=$3
	shift 3

	# shellcheck disable=SC2086
	ssh "$@" "$addr" $sudo sh -s -- "$timeout" <<'EOF'
set -eu
timeout=$1
system=$(readlink -f /run/current-system)
systemctl stop nixverse-revert.service 2>/dev/null || true
systemctl reset-failed nixverse-revert.service 2>/dev/null || true
rmdir /run/nixverse-revert.decided 2>/dev/null || true
# A script file, since systemd would expand ${...} in a command line.
cat >/run/nixverse-revert <<'SCRIPT'
system=$1
timeout=$2
# Transient units get a PATH without the system's tools.
PATH=$system/sw/bin:$PATH
# Count down only once the new system is active, so copying it to the node
# takes none of the time. Give up waiting for that after an hour.
waited=0
while [ "$(readlink -f /run/current-system)" = "$system" ]; do
	if [ "$waited" -ge 3600 ]; then
		exit
	fi
	sleep 1
	waited=$((waited + 1))
done
sleep "$timeout"
if ! mkdir /run/nixverse-revert.decided 2>/dev/null; then
	# The deploy reached this node in time.
	exit
fi
echo "nixverse did not reach this node within ${timeout}s, switching back to $system"
if [ "$(readlink -f /nix/var/nix/profiles/system)" != "$system" ]; then
	"$system/sw/bin/nix-env" --profile /nix/var/nix/profiles/system --set "$system"
fi
# Switching can fail transiently, e.g. when a login session ends while it
# reloads user units, and switching again is safe.
for attempt in 1 2 3; do
	if "$system/bin/switch-to-configuration" switch; then
		exit
	fi
	echo "switching back failed (attempt $attempt), retrying"
	sleep 5
done
exit 1
SCRIPT
systemd-run --quiet --collect --unit=nixverse-revert \
	--description='Revert the deploy unless nixverse reaches the node' \
	sh /run/nixverse-revert "$system" "$timeout"
EOF
}

# confirm_deploy ADDR SUDO TIMEOUT [SSH_ARG...] keeps the system deployed to
# ADDR, connecting anew until it succeeds or TIMEOUT seconds pass, to prove the
# deployed system can be reached. It fails if the unit start_revert_timer
# started has already decided to switch back. SUDO is "sudo" or empty.
confirm_deploy() {
	local addr=$1
	local sudo=$2
	local timeout=$3
	shift 3

	local deadline=$((SECONDS + timeout))
	while ((SECONDS < deadline)); do
		# A new connection, not one shared with the deploy. Exit status 255 means
		# ssh couldn't connect.
		local status=0
		# shellcheck disable=SC2086
		ssh "$@" -o ControlPath=none -o ConnectTimeout=10 "$addr" \
			$sudo sh -c "'mkdir /run/nixverse-revert.decided && (systemctl stop nixverse-revert.service || true)'" ||
			status=$?
		if [[ $status = 0 ]]; then
			# The deploy's shared connection may still lead to the node's old
			# address, so don't let later commands reuse it.
			ssh "$@" -O stop "$addr" 2>/dev/null || true
			return
		elif [[ $status != 255 ]]; then
			echo >&2 "Reached $addr after deploying, but it had already started switching back to its previous system"
			return 1
		fi
		sleep 5
	done
	echo >&2 "Could not reach $addr within ${timeout}s after deploying, it switches back to its previous system by itself"
	return 1
}

# switch_succeeded ADDR SUDO [SSH_ARG...] succeeds if the switch nixos-rebuild
# started on ADDR after start_revert_timer did, waiting for it to end. It's for
# when the connection that would have told was lost. SUDO is "sudo" or empty.
switch_succeeded() {
	local addr=$1
	local sudo=$2
	shift 2

	# shellcheck disable=SC2086
	ssh "$@" "$addr" $sudo sh -s <<'EOF'
unit=nixos-rebuild-switch-to-configuration.service
while systemctl is-active --quiet "$unit"; do
	sleep 1
done
# The unit is gone once it ends, but systemd logs this message if it succeeded.
journalctl --sync
journalctl --quiet --since "@$(stat -c %Y /run/nixverse-revert)" \
	UNIT="$unit" MESSAGE_ID=7ad2d189f7e94e70a38c781354912448 | grep -q .
EOF
}
