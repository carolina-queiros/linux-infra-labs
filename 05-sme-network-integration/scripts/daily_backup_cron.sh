#!/usr/bin/env bash
# Installs a daily backup of /etc and /home from the domain controller to the
# NFS share mounted at /mnt/backup.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "[!] run as root (sudo)" >&2
    exit 1
fi

install -m 755 /dev/stdin /usr/local/sbin/sme-backup <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
# without this check, if the NFS share isn't mounted, rsync --delete would
# happily fill the local disk under /mnt/backup instead
if ! mountpoint -q /mnt/backup; then
    logger -t sme-backup "/mnt/backup is not mounted, skipping backup"
    exit 1
fi
mkdir -p /mnt/backup/etc /mnt/backup/home
rsync -a --delete /etc/ /mnt/backup/etc/
rsync -a --delete /home/ /mnt/backup/home/
logger -t sme-backup "backup of /etc and /home finished"
SCRIPT

cat > /etc/cron.d/sme-daily-backup <<'CRON'
@daily root /usr/local/sbin/sme-backup
CRON
chmod 644 /etc/cron.d/sme-daily-backup
echo "[+] daily backup installed (/usr/local/sbin/sme-backup, /etc/cron.d/sme-daily-backup)"
