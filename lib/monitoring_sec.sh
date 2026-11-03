#!/usr/bin/env bash
# ==============================================================================
# lib/monitoring_sec.sh - VictoriaMetrics & Node Exporter Deployment
# Target: Linux (POSIX.1-2024 / Bash 5.1+)
# Rule: MONITORING_ENGINE="victoriametrics" only. No Grafana.
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_MONITORING_SEC_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_MONITORING_SEC_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

configure_target_monitoring() {
    local vm_port="${VM_PORT:-${DEFAULT_VM_PORT:-8428}}"
    local exporter_port="${NODE_EXPORTER_PORT:-${DEFAULT_NODE_EXPORTER_PORT:-9100}}"
    log_step "Deploying VictoriaMetrics TSDB & Node Exporter on ${TARGET_HOST} (Retention: ${TARGET_VM_RETENTION:-1m})"

    local local_exporter_script="$(dirname "${BASH_SOURCE[0]}")/../services/supabase-exporter.sh"
    local b64_exporter=""
    if [[ -f "$local_exporter_script" ]]; then
        b64_exporter="$(base64 -w0 "$local_exporter_script" 2>/dev/null || base64 "$local_exporter_script" | tr -d '\n')"
    fi

    local retention="${TARGET_VM_RETENTION:-1m}"
    if [[ "$retention" =~ ^[0-9]+m$ ]]; then
        retention="${retention%m}"
    fi
    if [[ -z "$retention" ]]; then
        retention="30d"
    fi

    local mon_script="
set -Eeuo pipefail

EXPORTER_PORT_NUM='${exporter_port}'
VM_PORT_NUM='${vm_port}'

# 1. Install Node Exporter (Isolated on 127.0.0.1:EXPORTER_PORT_NUM)
textfile_dir=\"/var/lib/node_exporter/textfile_collector\"
mkdir -p \"\$textfile_dir\"
chmod 0755 \"\$textfile_dir\"

if ! command -v node_exporter >/dev/null 2>&1 && ! command -v prometheus-node-exporter >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq >/dev/null 2>&1 || true
    apt-get install -y -qq prometheus-node-exporter >/dev/null 2>&1 || true
fi

# Determine binary path
bin_node=\"/usr/bin/prometheus-node-exporter\"
if command -v node_exporter >/dev/null 2>&1; then
    bin_node=\"\$(command -v node_exporter)\"
elif command -v prometheus-node-exporter >/dev/null 2>&1; then
    bin_node=\"\$(command -v prometheus-node-exporter)\"
fi

# Stop default package service if present to avoid unconfigured port bindings
systemctl stop prometheus-node-exporter >/dev/null 2>&1 || true
systemctl disable prometheus-node-exporter >/dev/null 2>&1 || true

# Install hardened systemd unit for node_exporter on loopback
cat << EOF > /etc/systemd/system/node_exporter.service
[Unit]
Description=Prometheus Node Exporter (Isolated Loopback)
After=network.target

[Service]
Type=simple
User=root
ExecStart=\${bin_node} --web.listen-address=127.0.0.1:\${EXPORTER_PORT_NUM} --collector.textfile.directory=\${textfile_dir}
Restart=always
RestartSec=5s
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now node_exporter
systemctl restart node_exporter

# 2. Install VictoriaMetrics single-node TSDB (Isolated on loopback)
data_dir=\"/var/lib/victoria-metrics\"
config_dir=\"/etc/victoria-metrics\"
mkdir -p \"\$data_dir\" \"\$config_dir\"
chmod 0750 \"\$data_dir\"

if ! command -v victoria-metrics >/dev/null 2>&1; then
    arch=\$(uname -m)
    case \"\$arch\" in
        x86_64|amd64) arch_tag=\"amd64\" ;;
        aarch64|arm64) arch_tag=\"arm64\" ;;
        *) arch_tag=\"amd64\" ;;
    esac
    vm_ver=\"v1.107.0\"
    vm_url=\"https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download/\${vm_ver}/victoria-metrics-linux-\${arch_tag}-\${vm_ver}.tar.gz\"
    tmp_vm=\$(mktemp -d)
    if curl -fsSL -m 45 \"\$vm_url\" -o \"\$tmp_vm/vm.tar.gz\"; then
        tar -xzf \"\$tmp_vm/vm.tar.gz\" -C \"\$tmp_vm\"
        mv \"\$tmp_vm/victoria-metrics-prod\" /usr/local/bin/victoria-metrics
        chmod 0755 /usr/local/bin/victoria-metrics
    fi
    rm -rf \"\$tmp_vm\"
fi

# Generate scrape configuration
cat << EOF > \"\${config_dir}/scrape.yml\"
global:
  scrape_interval: 15s
  scrape_timeout: 10s

scrape_configs:
  - job_name: 'node'
    static_configs:
      - targets: ['127.0.0.1:\${EXPORTER_PORT_NUM}']
        labels:
          instance: '${TARGET_HOST}'
          env: '${TARGET_ENV}'
EOF
chmod 0644 \"\${config_dir}/scrape.yml\"

# Install VictoriaMetrics systemd service
cat << EOF > /etc/systemd/system/victoria-metrics.service
[Unit]
Description=VictoriaMetrics TSDB (Isolated Loopback)
After=network.target

[Service]
Type=simple
User=root
ExecStart=/usr/local/bin/victoria-metrics -httpListenAddr=127.0.0.1:\${VM_PORT_NUM} -storageDataPath=\${data_dir} -retentionPeriod=${retention} -promscrape.config=\${config_dir}/scrape.yml
Restart=always
RestartSec=5s
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now victoria-metrics
systemctl restart victoria-metrics

# 3. Deploy Supabase Exporter Script & Systemd Timer
install_exporter=\"/usr/local/bin/supabase-exporter.sh\"
if [ -n '${b64_exporter}' ]; then
    echo '${b64_exporter}' | base64 -d > \"\$install_exporter\"
    chmod 0755 \"\$install_exporter\"
fi

cat << EOF > /etc/systemd/system/supabase-exporter.service
[Unit]
Description=Supabase Stack Metric Exporter
After=network.target

[Service]
Type=oneshot
ExecStart=\${install_exporter}
EOF

cat << EOF > /etc/systemd/system/supabase-exporter.timer
[Unit]
Description=Run Supabase Metric Exporter every 15s

[Timer]
OnBootSec=15s
OnUnitActiveSec=15s
AccuracySec=1s

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now supabase-exporter.timer
\"\$install_exporter\" || true
"
    remote_sudo "$mon_script" 90
    log_success "VictoriaMetrics monitoring stack and Supabase exporter active on ${TARGET_HOST}."
}
