#!/usr/bin/env bash
# OpenZFS: RAIDZ1 pool on 3 disks + mirrored SLOG on 2 more, and an lz4 dataset
#
# usage: sudo ./setup_zfs_pool.sh <disk1> <disk2> <disk3> <log1> <log2>
#   better with stable names, e.g. /dev/disk/by-id/..., because /dev/sdX can
#   change between boots and zpool remembers whatever path you gave it
#
# On Debian, ZFS lives in "contrib" and is built as a DKMS module, so contrib
# has to be enabled in /etc/apt/sources.list and the kernel headers installed.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "[!] run as root (sudo)" >&2
    exit 1
fi
if [ "$#" -ne 5 ]; then
    echo "usage: $0 <3 pool disks> <2 log disks>" >&2
    exit 1
fi

if ! command -v zpool >/dev/null; then
    apt-get update
    apt-get install -y "linux-headers-$(uname -r)" zfs-dkms zfsutils-linux
    modprobe zfs
fi

zpool create userpool raidz1 "$1" "$2" "$3" log mirror "$4" "$5"
zfs create -o compression=lz4 userpool/users

zpool status userpool
zfs list -o name,used,avail,compression,mountpoint
