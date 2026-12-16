# SNMPv3 Agent, Custom Metrics, Alerts & SMIv2 MIB

Net-SNMP agent on Debian with SNMPv3 only (SHA + AES), extra metrics from a Python script, CPU and disk alerts sent as informs to `snmptrapd`, and a custom MIB. Re-tested on Debian 12 (Net-SNMP 5.9.3); screenshots are in the [main README](../README.md#re-tested-snmpv3-agent-and-alerts-lab-04).

## Files

- `configs/snmpd.conf`: agent on `127.0.0.1:161`, user `sysadmin` (read-only, `authPriv`), `extend` for `monitor.py`, the two `monitor` alerts.
- `configs/snmptrapd.conf`: accepts and logs the informs from the local agent.
- `configs/systemd/`: two drop-ins for Debian's units (see below).
- `scripts/monitor.py`: prints SSH sessions, 1 min load and kernel entropy, one per line, read under `.1.3.6.1.4.1.8072.1.3.2`.
- `mibs/LAB-ENVIRONMENT-MIB.txt`: `sensorTable` indexed by `nodeID` (temperature, humidity, battery level, last contact) and `batteryLowNotification`. Passes `smilint -l 6`.

## Alerts

| Trigger | Rule | Fires when |
|---|---|---|
| `cpu_high` | `monitor -I -r 10 ... .1.3.6.1.4.1.2021.11.11.0 < 20` | idle CPU (`ssCpuIdle`) under 20%, i.e. CPU over 80% |
| `disk_almost_full` | `disk / 1000000` + `monitor -r 10 ... .1.3.6.1.4.1.2021.9.1.100 != 0` | less than ~1 GB free on `/` (`dskErrorFlag`) |

## Setup on Debian 12

~~~bash
sudo apt-get install -y snmpd snmp snmptrapd
sudo install -m 755 scripts/monitor.py /usr/local/bin/monitor.py
sudo cp configs/snmpd.conf /etc/snmp/snmpd.conf
sudo cp configs/snmptrapd.conf /etc/snmp/snmptrapd.conf
sudo mkdir -p /etc/systemd/system/snmpd.service.d /etc/systemd/system/snmptrapd.service.d
sudo cp configs/systemd/snmpd.service.d/*.conf /etc/systemd/system/snmpd.service.d/
sudo cp configs/systemd/snmptrapd.service.d/*.conf /etc/systemd/system/snmptrapd.service.d/
sudo systemctl daemon-reload

# users are created with the agent stopped; passwords never go in the repo
sudo systemctl stop snmpd
sudo tee -a /var/lib/snmp/snmpd.conf >/dev/null <<'USERS'
createUser sysadmin SHA "<auth pass>" AES "<priv pass>"
createUser internalUser SHA "<auth pass>"
USERS
sudo systemctl restart snmptrapd snmpd

snmpwalk -v3 -l authPriv -u sysadmin -a SHA -A '<auth pass>' -x AES -X '<priv pass>' \
  localhost .1.3.6.1.4.1.8072.1.3.2.4.1.2
sudo journalctl -u snmptrapd -f    # informs show up here
~~~

Debian has no standard MIB files (they are in `snmp-mibs-downloader`, non-free), so output shows numeric OIDs and the config uses numbers instead of names.

## Debian-specific gotchas

- The stock `snmpd.service` passes `-I -smux,mteTrigger,mteTriggerConf`, which disables `monitor`. `enable-monitor.conf` keeps only `-I -smux`.
- The stock `snmptrapd.service` logs with `-LOw`, so received informs are not logged. `log-traps.conf` uses `-LOi`.
- `/etc/snmp/snmpd.conf` is root-only on Debian, so reading it needs `sudo`.

The longer story of why the alerts never fired at first is in the [main README](../README.md#things-that-went-wrong-and-what-i-changed).
