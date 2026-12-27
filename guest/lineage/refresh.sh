#!/bin/sh
set -eu
if [ $# -ne 1 ]; then
    echo "usage: refresh.sh IMAGES" >&2
    exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
disk=$1/system.disk
work=$(mktemp -d "${TMPDIR:-/var/tmp}/refresh.XXXXXX")
trap 'rm -rf "$work"' EXIT
start=$(sfdisk -d "$disk" | grep 'name="system_ext"' | sed 's/.*start= *\([0-9]*\).*/\1/')
debugfs -R "dump /bin/sinty-tasks $work/sinty-tasks" "$disk?offset=$((start * 512))" 2>/dev/null
[ -s "$work/sinty-tasks" ] || { echo "refresh.sh: $disk has no sinty-tasks" >&2; exit 1; }
sh "$here/adapt.sh" "$1" --tasks "$work/sinty-tasks" --heads "$here/SintyHeads.apk"
