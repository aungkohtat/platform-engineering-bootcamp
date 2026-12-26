#!/usr/bin/env bash
# Every node: kernel limits, file limits, journal cap and clock sync (course lessons 0001
# step 4 and 0005). Files, not `sysctl -w`, so the values survive a reboot.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

# kubeadm joins and etcd both need the nodes to agree on the time.
apt-get install -y -q chrony
systemctl enable --now chrony

# nf_conntrack must be loaded before its sysctls exist, or they are silently skipped.
echo nf_conntrack >/etc/modules-load.d/kyl-tuning.conf
modprobe nf_conntrack

# The course uses nf_conntrack_max = 1000000 on 8 GB workers and says to size it to the
# memory you have. These VMs have about 3 GB.
cat >/etc/sysctl.d/99-kyl-tuning.conf <<'CONF'
net.netfilter.nf_conntrack_max = 262144
net.netfilter.nf_conntrack_tcp_timeout_established = 86400
net.core.somaxconn = 32768
net.ipv4.tcp_max_syn_backlog = 8192
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
fs.file-max = 2097152
fs.inotify.max_user_instances = 8192
fs.inotify.max_user_watches = 524288
CONF
sysctl --system >/dev/null

cat >/etc/security/limits.d/99-kyl.conf <<'CONF'
*  soft  nofile  1048576
*  hard  nofile  1048576
CONF

mkdir -p /etc/systemd/journald.conf.d
cat >/etc/systemd/journald.conf.d/99-kyl.conf <<'CONF'
[Journal]
SystemMaxUse=2G
SystemMaxFileSize=200M
CONF
systemctl restart systemd-journald

# No surprise upgrades or reboots mid-lab. Not every image ships the unit.
systemctl disable --now unattended-upgrades 2>/dev/null || true
