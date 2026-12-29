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
