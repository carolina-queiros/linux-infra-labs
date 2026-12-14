#!/usr/bin/env bash
# RAID 6 (mdadm) with 2 hot spares + LVM2 (linear, mirrored and striped LVs)
#
# usage: sudo ./setup_raid6_lvm.sh <6 x ~100MB disks> <2 x ~200MB disks>
#   e.g. sudo ./setup_raid6_lvm.sh /dev/sd{b,c,d,e,f,g} /dev/sdh /dev/sdi
#
# THIS WIPES EVERY DISK YOU PASS IN. It refuses to run if any of them already
# has a partition table, a filesystem or RAID/LVM metadata.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "[!] run as root (sudo)" >&2
    exit 1
fi
if [ "$#" -ne 8 ]; then
    echo "usage: $0 <6 raid disks> <2 extra disks>" >&2
    exit 1
fi

RAID_DISKS=("${@:1:6}")
EXTRA1="$7"
EXTRA2="$8"

for d in "$@"; do
    if [ ! -b "$d" ]; then
        echo "[!] $d is not a block device" >&2
        exit 1
    fi
    if [ -n "$(wipefs -n "$d" 2>/dev/null | tail -n +2)" ]; then
        echo "[!] $d is not empty (wipefs found signatures), refusing to touch it" >&2
        exit 1
    fi
done

echo '[*] a) RAID 6 with 4 active disks and 2 hot spares'
mdadm --create /dev/md0 --run --level=6 --raid-devices=4 --spare-devices=2 "${RAID_DISKS[@]}"

echo '[*] b) waiting for the initial resync, then the layout'
mdadm --wait /dev/md0 || true
mdadm --detail /dev/md0
cat /proc/mdstat

echo '[*] c) physical volumes'
pvcreate /dev/md0 "$EXTRA1" "$EXTRA2"

echo '[*] d) volume group vg0 on md0 and the first extra disk'
vgcreate vg0 /dev/md0 "$EXTRA1"

echo '[*] e) linear LV lv0, 200M, ext4'
lvcreate -y -L 200M -n lv0 vg0
mkfs.ext4 -q /dev/vg0/lv0
mkdir -p /mnt/vg0-lv0
mount /dev/vg0/lv0 /mnt/vg0-lv0
# for a permanent mount, add to /etc/fstab:
#   /dev/mapper/vg0-lv0  /mnt/vg0-lv0  ext4  defaults,nofail  0  2

echo '[*] f) second extra disk into vg0'
vgextend vg0 "$EXTRA2"

echo '[*] g) mirrored LV lv1, 52M with one mirror (uses 2 x 52M)'
lvcreate -y -m 1 -L 52M -n lv1 vg0

echo '[*] h) striped LV lv2, 190M over 2 stripes'
lvcreate -y -i 2 -L 190M -n lv2 vg0

echo '[*] i) growing lv0 by 60M while mounted'
lvextend -L +60M --resizefs /dev/vg0/lv0
df -h /mnt/vg0-lv0

echo '[*] j) where each LV ended up (physical extents)'
pvdisplay -m /dev/md0 "$EXTRA1" "$EXTRA2"
lvs -a -o lv_name,lv_size,segtype,devices vg0

echo '[+] done. To simulate a disk failure and watch a spare take over:'
echo "    mdadm /dev/md0 --fail ${RAID_DISKS[0]} && mdadm /dev/md0 --remove ${RAID_DISKS[0]}"
echo '    watch cat /proc/mdstat'
