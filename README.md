# Linux Systems & Network Infrastructure Labs

![ci](https://github.com/carolina-queiros/linux-infra-labs/actions/workflows/ci.yml/badge.svg)

Configs, scripts and notes from the labs of a university Linux systems and network administration course: SSH hardening, RAID/LVM/ZFS, redundant DNS/DHCP, SNMPv3 monitoring and a small company network.

These are coursework labs, not a product. In December 2026 I went back through them: I fixed the security problems I found, made the scripts safe to run, added CI, and re-ran the storage and SNMP labs on a Debian 12 (arm64) VM in UTM. The other labs are checked by CI only (syntax and config validation), not re-run end to end.

## Modules

| Lab | What it covers | Status |
|---|---|---|
| [01-virtualization-ssh](./01-virtualization-ssh) | Debian base template, Ed25519 keys, hardened `sshd_config`, nested Proxmox network isolation | notes + config |
| [02-storage-raid-lvm-zfs](./02-storage-raid-lvm-zfs) | `mdadm` RAID 6 with 2 hot spares and a disk failure, LVM2 linear/raid1/striped LVs with online resize, OpenZFS RAIDZ1 | **RAID/LVM re-tested**, ZFS script not re-run |
| [03-ha-dns-dhcp](./03-ha-dns-dhcp) | BIND9 primary/secondary, ISC DHCP failover, DDNS signed with TSIG | validated in CI |
| [04-snmpv3-telemetry-mib](./04-snmpv3-telemetry-mib) | Net-SNMP v3 (SHA + AES), Python `extend` metrics, CPU/disk alerts sent as informs, custom SMIv2 MIB | **re-tested** |
| [05-sme-network-integration](./05-sme-network-integration) | pfSense + OpenVPN, Samba 4 AD, NFSv4 exports, daily `rsync` backup | notes + config |

## What CI checks

`.github/workflows/ci.yml` runs on every push:

- `shellcheck` on every shell script;
- `py_compile` on `monitor.py`;
- `named-checkconf` / `named-checkzone` on the BIND9 files and `dhcpd -t` on the DHCP config, with a throwaway TSIG key generated in the job (the real key is not in the repo);
- `smilint -l 6` on the MIB, failing on any warning.

## Re-tested: RAID 6 + LVM (lab 02)

Run on 8 loop devices (6 x 100M for the array, 2 x 200M extra), so nothing real gets wiped:

~~~bash
mkdir -p ~/disks && cd ~/disks
for i in 1 2 3 4 5 6; do truncate -s 100M raid$i.img; done
truncate -s 200M extra1.img extra2.img
R=(); for i in 1 2 3 4 5 6; do R+=("$(sudo losetup -f --show raid$i.img)"); done
E1=$(sudo losetup -f --show extra1.img); E2=$(sudo losetup -f --show extra2.img)
sudo ./02-storage-raid-lvm-zfs/scripts/setup_raid6_lvm.sh "${R[@]}" "$E1" "$E2"
~~~

Array with 4 active disks and 2 spares; `lv0` (linear, grown from 200M to 260M while mounted), `lv1` (raid1, its two images on different PVs) and `lv2` (striped, 192M because LVM rounds 190M up to whole 4M extents on each stripe):

![RAID 6 and LVM after setup](docs/screenshots/01-raid6-lvm-setup.png)

Failing and removing `loop0`: the spare `loop5` takes its slot, the array is back to `[4/4] [UUUU]` and one spare is left:

![disk failure and spare rebuild](docs/screenshots/02-raid6-disk-failure-spare-rebuild.png)

## Re-tested: SNMPv3 agent and alerts (lab 04)

Metrics from `monitor.py` read over SNMPv3 `authPriv` (SHA + AES) match what the script prints by itself:

![SNMPv3 authPriv walk of the extend output](docs/screenshots/03-snmpv3-authpriv-extend.png)

What the agent refuses: no auth, a wrong password, SNMPv2c, `internalUser` without its password, and `internalUser` outside its view:

![refused requests](docs/screenshots/04-snmpv3-access-denied.png)

Under a load that is mostly kernel time (`yes > /dev/null`), user CPU stops at about 32% while idle CPU goes to 0. That is why the alert now watches idle CPU:

![ssCpuUser vs ssCpuIdle under load](docs/screenshots/05-cpu-load-user-vs-idle.png)

The `cpu_high` inform arriving at `snmptrapd` (`mteTriggerFired`, trigger `cpu_high`, `ssCpuIdle` = 3):

![cpu_high inform in snmptrapd](docs/screenshots/06-snmptrapd-cpu-high-inform.png)

## Things that went wrong (and what I changed)

**Security problems in the original commits**

- The DDNS TSIG secret was committed in plain text in the BIND9 and DHCP configs. Both now `include` a key file made with `tsig-keygen`, which stays out of the repo. The old key is still in the git history; it was only ever used in the lab network.
- `snmpd.conf` had the v3 passwords in it. Users are now created in `/var/lib/snmp/snmpd.conf` with the agent stopped, and the repo has no passwords.
- `/etc/exports` also exported `/home/shared` read-only to `*`, so any host that could reach the server could mount it. Removed; the share is now only exported to the lab subnet.
- In `sshd_config` the `Include` line was at the top, so a drop-in file could override the hardened settings (sshd keeps the first value it reads). It is now at the end.

**Scripts that could wipe the wrong disk**

- The storage scripts had the disks hardcoded (`/dev/sdb` to `/dev/sdi`). They now take the disks as arguments. The RAID/LVM script refuses any disk where `wipefs` finds a signature; the ZFS one relies on `zpool create` without `-f`, which already refuses disks that are in use. The ZFS script also installs `zfs-dkms` and the kernel headers it needs.
- The backup cron job now checks `mountpoint -q` first, so it can't `rsync --delete` into an empty local directory when the NFS share is not mounted.

**The SNMP alerts never worked.** Re-running lab 04 on Debian 12 turned up five separate problems before `cpu_high` fired:

1. Debian's `snmpd.service` starts the agent with `-I -smux,mteTrigger,mteTriggerConf`, which turns off the module that runs `monitor` lines. Fixed with the drop-in `configs/systemd/snmpd.service.d/enable-monitor.conf`.
2. Debian ships without the standard MIB files, so `snmpd` rejected `dskErrorFlag` ("unknown monitor OID") and dropped the disk alert. It now uses the numeric OID.
3. The CPU rule watched `ssCpuUser`, which ignores time spent in the kernel. It now fires on `ssCpuIdle < 20`.
4. `internalUser` had no password, but internal queries always run at `authNoPriv` (checked in the Net-SNMP 5.9.3 source), so every poll came back empty. It now has an auth password and `rouser ... auth`.
5. The last one: without `-I`, `monitor` treats `.1.3.6.1.4.1.2021.11.11.0` as a table and walks *below* `.0`, finds nothing and never fires. `snmpd -Ddisman:event:trigger` showed `Returned non-integer result(s) ... 0` on every poll. `mteTriggerFailures` stayed at 0 the whole time, so it hid the problem.

On top of that, Debian's `snmptrapd` only logs at warning level (`-LOw`), so received informs never showed up in the journal. The drop-in `log-traps.conf` sets `-LOi`.

**CI.** The first run failed at `dhcpd -t`: on the Ubuntu runner AppArmor only lets `dhcpd` read from `/etc/dhcp`, so the job now tests a copy there.

**MIB.** `smilint` reported 2 errors (no `REVISION` for the last update, and the not-accessible index `nodeID` listed in a notification) and 7 warnings. The MIB now passes `smilint -l 6` with no output.

## Known limitations

- Labs 01, 03 and 05 were not re-run in 2026. They depend on several VMs, pfSense and a Windows client that I no longer have set up.
- The zones use `linux.local`. `.local` is reserved for mDNS (RFC 6762), so on a real network `lab.internal` or a real subdomain would be the right choice. I kept it to match the lab report.
- The ZFS script was fixed and passes `shellcheck` but was not re-run.
- `informsink` uses SNMPv2c over localhost. Sending informs to another host should use a v3 `trapsess` instead.

## License

MIT, see [LICENSE](./LICENSE).
