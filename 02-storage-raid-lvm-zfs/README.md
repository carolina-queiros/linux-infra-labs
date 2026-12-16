# Linux Storage Management: RAID 6 (mdadm), LVM2 & OpenZFS

Scripts and commands used to configure software RAID 6 with hot-spares, LVM2 logical volumes, and OpenZFS pools on Debian.

## 1. RAID 6 Array & LVM2 (`scripts/setup_raid6_lvm.sh`)

Configures `/dev/md0` from 6 disks (4 active + 2 hot spares) and builds LVM2 on `/dev/md0` plus 2 extra disks. The disks are passed as arguments and the script refuses any disk that is not empty:

~~~bash
sudo ./scripts/setup_raid6_lvm.sh /dev/sd{b,c,d,e,f,g} /dev/sdh /dev/sdi
~~~

Re-tested on loop devices in December 2026; commands and screenshots are in the [main README](../README.md#re-tested-raid-6--lvm-lab-02).

- **Linear LV (`lv0`):** 200MB formatted with `ext4`, mounted at `/mnt/vg0-lv0`, and later extended by +60MB online (`lvextend -L +60M --resizefs`).
- **Mirrored LV (`lv1`):** 52MB with 1 mirror (`-m 1`), consuming 2x52MB from `vg0`.
- **Striped LV (`lv2`):** 190MB requested across 2 stripes (`-i 2`); LVM rounds it to 192MB so each stripe gets whole 4MB extents.
- **Fault Simulation:** Tested hot-spare rebuild by failing `/dev/sdb` (`mdadm /dev/md0 --fail /dev/sdb && mdadm /dev/md0 --remove /dev/sdb`).
- **PE Auditing:** Used `pvdisplay -m` on `/dev/md0`, `/dev/sdh`, and `/dev/sdi` to inspect Physical Extent allocation per Logical Volume.

## 2. OpenZFS Pool (`scripts/setup_zfs_pool.sh`)

Takes 5 disks as arguments and sets up `userpool` in `RAIDZ1` (3 disks) with a mirrored Separate Intent Log (`log mirror` on the 4th and 5th disks) and an `lz4`-compressed dataset (`userpool/users`). Installs `zfs-dkms` and the kernel headers first. There is no `-f` on `zpool create`, so it refuses disks that are already in use. Not re-run in 2026.
