#!/usr/bin/env bash
# ==============================================================================
# lib/deploy_prep.sh - Target host OS validation, Docker engine & prerequisite setup
# ==============================================================================

# Include guard
[[ -n "${_SUPA_DEPLOY_PREP_SH_LOADED:-}" ]] && return 0
_SUPA_DEPLOY_PREP_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"
# shellcheck source=lib/docker_perimeter.sh
source "$(dirname "${BASH_SOURCE[0]}")/docker_perimeter.sh"

# Install system prerequisites, validate Ubuntu 24.04/26.04 LTS, configure Docker & perimeter
prepare_target_host() {
    local skip_deps="${1:-0}"
    local with_aws="${2:-0}"

    log_step "Preparing target host ${TARGET_USER}@${TARGET_HOST} (skip_deps=${skip_deps}, with_aws=${with_aws})"

    local url_apt_repo="${URL_DOCKER_APT_REPO:-https://download.docker.com/linux}"
    local url_aws_cli="${URL_AWS_CLI_V2:-https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip}"
    local dir_mode_std="${DIR_MODE_STD:-0755}"
    local docker_mirror="${TARGET_DOCKER_REGISTRY_MIRROR:-${DEFAULT_DOCKER_REGISTRY_MIRROR:-}}"
    local supported_os_id="${SUPPORTED_OS_ID:-ubuntu}"
    local supported_os_versions="${SUPPORTED_OS_VERSIONS:-24.04 26.04}"
    local enable_auto_lvextend="${ENABLE_AUTO_LVEXTEND:-false}"
    local disable_ipv6="${DISABLE_IPV6:-false}"
    local aws_cli_sha256="${AWS_CLI_V2_SHA256:-}"
    local docker_gpg_fp="9DC858229FC7DD38854AE2D88D81803C0EBFCD88"

    local prep_script="
set -Eeuo pipefail

URL_APT_REPO='${url_apt_repo}'
URL_AWS_CLI='${url_aws_cli}'
DIR_MODE='${dir_mode_std}'
DOCKER_MIRROR='${docker_mirror}'
REQ_OS_ID='${supported_os_id}'
REQ_OS_VERSIONS='${supported_os_versions}'
AUTO_LVEXTEND='${enable_auto_lvextend}'
OPT_DISABLE_IPV6='${disable_ipv6}'
AWS_CLI_SHA256='${aws_cli_sha256}'
DOCKER_GPG_FP='${docker_gpg_fp}'

# Prioritize IPv4 (with millisecond-precision backup before modification)
if [ -f /etc/gai.conf ]; then
    if ! grep -q 'precedence ::ffff:0:0/96 100' /etc/gai.conf 2>/dev/null; then
        cp -p /etc/gai.conf \"/etc/gai.conf.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
        echo 'precedence ::ffff:0:0/96 100' >> /etc/gai.conf
    fi
else
    echo 'precedence ::ffff:0:0/96 100' > /etc/gai.conf
fi

# Opt-in IPv6 disabling (never disables loopback ::1 so Envoy/local services stay healthy)
if [ \"\$OPT_DISABLE_IPV6\" = 'true' ]; then
    sysctl -w net.ipv6.conf.all.disable_ipv6=1 -w net.ipv6.conf.default.disable_ipv6=1 >/dev/null
    mkdir -p /etc/sysctl.d
    sysctl_conf='/etc/sysctl.d/99-supabase-stack.conf'
    if [ -f \"\$sysctl_conf\" ]; then
        if ! grep -q '^net\.ipv6\.conf\.all\.disable_ipv6' \"\$sysctl_conf\"; then
            cp -p \"\$sysctl_conf\" \"\${sysctl_conf}.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
            printf 'net.ipv6.conf.all.disable_ipv6 = 1\nnet.ipv6.conf.default.disable_ipv6 = 1\n' >> \"\$sysctl_conf\"
        fi
    else
        printf 'net.ipv6.conf.all.disable_ipv6 = 1\nnet.ipv6.conf.default.disable_ipv6 = 1\n' > \"\$sysctl_conf\"
    fi
    sysctl -p \"\$sysctl_conf\" >/dev/null
fi

# Ensure reliable DNS resolution by disabling default DNS routing on interfaces lacking a default gateway
if command -v resolvectl >/dev/null 2>&1; then
    def_iface=\$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if(\$i==\"dev\") print \$(i+1)}' | head -n1)
    if [ -n \"\$def_iface\" ]; then
        for iface in \$(resolvectl --no-legend 2>/dev/null | awk '{print \$2}'); do
            if [ \"\$iface\" != \"\$def_iface\" ]; then
                resolvectl default-route \"\$iface\" no
            fi
        done
    fi
fi

# Opt-in LVM logical volume expansion
if [ \"\$AUTO_LVEXTEND\" = 'true' ] && command -v lvextend >/dev/null 2>&1; then
    lv_root=\$(df / | tail -n1 | tr -s ' ' | cut -d' ' -f1)
    case \"\$lv_root\" in
        /dev/mapper/*)
            lvextend -l +100%FREE \"\$lv_root\" -r
            ;;
    esac
fi

# Strict OS validation: Ubuntu Server 24.04 & 26.04 only
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS_ID=\"\${ID:-}\"
    OS_VERSION_ID=\"\${VERSION_ID:-}\"
    OS_CODENAME=\"\${VERSION_CODENAME:-}\"
else
    echo 'ERROR: /etc/os-release missing' >&2
    exit 1
fi

if [ \"\$OS_ID\" != \"\$REQ_OS_ID\" ]; then
    echo \"ERROR: Unsupported OS '\${OS_ID}'. Only Ubuntu Server (\${REQ_OS_VERSIONS}) is supported.\" >&2
    exit 1
fi

case \" \${REQ_OS_VERSIONS} \" in
    *\" \${OS_VERSION_ID} \"*) ;;
    *)
        echo \"ERROR: Unsupported Ubuntu version '\${OS_VERSION_ID}'. Only Ubuntu Server (\${REQ_OS_VERSIONS}) is supported.\" >&2
        exit 1
        ;;
esac

if [ '${skip_deps}' != '1' ]; then
    # Wait for background apt/dpkg lock to release (e.g. cloud-init / unattended-upgrades)
    for _i in \$(seq 1 120); do
        if fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || fuser /var/lib/apt/lists/lock >/dev/null 2>&1 || fuser /var/lib/dpkg/lock >/dev/null 2>&1; then
            echo \"Waiting for background apt/dpkg lock to release (attempt \${_i}/120)...\"
            sleep 5
        else
            break
        fi
    done
    export DEBIAN_FRONTEND=noninteractive
    timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get update -qq -y
    timeout ${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}s apt-get install -qq -y curl git openssl jq ca-certificates apt-transport-https gnupg lsb-release unzip

    if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
        echo 'Installing Docker Engine and Compose plugin...'
        install -m \"\$DIR_MODE\" -d /etc/apt/keyrings
        tmp_gpg=\$(mktemp)
        curl -fsSL --max-time 15 --connect-timeout 5 \"\${URL_APT_REPO}/ubuntu/gpg\" -o \"\$tmp_gpg\"
        actual_fp=\$(gpg --show-keys --with-colons \"\$tmp_gpg\" | awk -F: '\$1==\"fpr\"{print toupper(\$10); exit}')
        if [ \"\$actual_fp\" != \"\$DOCKER_GPG_FP\" ]; then
            rm -f \"\$tmp_gpg\"
            echo \"ERROR: Docker APT GPG fingerprint mismatch (got '\${actual_fp}', expected '\${DOCKER_GPG_FP}').\" >&2
            exit 1
        fi
        gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg \"\$tmp_gpg\"
        rm -f \"\$tmp_gpg\"
        chmod a+r /etc/apt/keyrings/docker.gpg
        codename=\"\${OS_CODENAME:-\$(lsb_release -cs)}\"
        if [ -z \"\$codename\" ]; then
            echo 'ERROR: Could not determine Ubuntu codename for Docker APT repository.' >&2
            exit 1
        fi
        echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \${URL_APT_REPO}/ubuntu \${codename} stable\" > /etc/apt/sources.list.d/docker.list
        timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get update -y
        timeout ${DEFAULT_EXTENDED_TIMEOUT_SEC:-300}s apt-get install -qq -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    fi
fi

# Optional AWS CLI v2 installation with mandatory integrity verification
if [ '${with_aws}' = '1' ] && ! command -v aws >/dev/null 2>&1; then
    echo 'Installing AWS CLI v2 (with checksum verification)...'
    if ! command -v unzip >/dev/null 2>&1; then
        timeout ${DEFAULT_BACKUP_TIMEOUT_SEC:-120}s apt-get install -qq -y unzip
    fi
    tmp_aws=\$(mktemp -d)
    trap 'rm -rf \"\$tmp_aws\"' EXIT
    curl -fsSL --max-time 60 --connect-timeout 10 \"\${URL_AWS_CLI}\" -o \"\$tmp_aws/awscliv2.zip\"
    if [ -n \"\$AWS_CLI_SHA256\" ]; then
        printf '%s  %s\n' \"\$AWS_CLI_SHA256\" \"\$tmp_aws/awscliv2.zip\" | sha256sum -c -
    else
        echo 'ERROR: AWS_CLI_V2_SHA256 must be configured to verify awscliv2.zip integrity.' >&2
        exit 1
    fi
    unzip -q \"\$tmp_aws/awscliv2.zip\" -d \"\$tmp_aws\"
    \"\$tmp_aws/aws/install\"
    rm -rf \"\$tmp_aws\"
    trap - EXIT
fi

# Configure Docker daemon defaults (backup before edit, restart only if changed)
install -m \"\$DIR_MODE\" -d /etc/docker
daemon_changed=0
if [ ! -f /etc/docker/daemon.json ]; then
    mirror_line=''
    [ -n \"\$DOCKER_MIRROR\" ] && mirror_line=\"  \\\"registry-mirrors\\\": [\\\"\$DOCKER_MIRROR\\\"],\"
    {
        echo '{'
        [ -n \"\$mirror_line\" ] && printf '%s\n' \"\$mirror_line\"
        printf '  \"log-driver\": \"json-file\",\n  \"log-opts\": {\"max-size\": \"50m\", \"max-file\": \"3\"},\n  \"max-concurrent-downloads\": 2\n}\n'
    } > /etc/docker/daemon.json
    daemon_changed=1
elif [ -n \"\$DOCKER_MIRROR\" ] && ! grep -q 'registry-mirrors' /etc/docker/daemon.json 2>/dev/null; then
    cp -p /etc/docker/daemon.json \"/etc/docker/daemon.json.bak.\$(date +%Y%m%d_%H%M%S_%3N)\"
    jq --arg m \"\$DOCKER_MIRROR\" '. + {\"registry-mirrors\": [\$m]}' /etc/docker/daemon.json > /etc/docker/daemon.json.tmp
    mv /etc/docker/daemon.json.tmp /etc/docker/daemon.json
    daemon_changed=1
fi

# Start docker (restart only if daemon.json changed) and configure group (0660 socket)
systemctl enable --now docker
if [ \"\$daemon_changed\" -eq 1 ]; then
    systemctl restart docker
fi
usermod -aG docker '${TARGET_USER}'
chgrp docker /var/run/docker.sock
chmod 660 /var/run/docker.sock
"
    # Derive outer remote_sudo timeout from inner apt/curl/probe timeouts (avoids premature 300s kill)
    local prep_timeout_sec="${DEFAULT_START_TIMEOUT_SEC:-600}"
    if [[ "$skip_deps" != "1" ]]; then
        prep_timeout_sec=$((${DEFAULT_BACKUP_TIMEOUT_SEC:-120} + ${DEFAULT_BACKUP_TIMEOUT_SEC:-120} + ${DEFAULT_EXTENDED_TIMEOUT_SEC:-300} + ${DEFAULT_EXTENDED_TIMEOUT_SEC:-300} + ${DEFAULT_PROBE_TIMEOUT_SEC:-15} + ${DEFAULT_OPERATION_TIMEOUT_SEC:-60}))
    fi
    if [[ "$with_aws" == "1" ]]; then
        prep_timeout_sec=$((prep_timeout_sec + ${DEFAULT_BACKUP_TIMEOUT_SEC:-120} + ${DEFAULT_OPERATION_TIMEOUT_SEC:-60}))
    fi
    remote_sudo "$prep_script" "$prep_timeout_sec"
    # Reset local SSH ControlMaster multiplexing socket so new group membership takes effect
    ssh_reset_control_master
    # Configure autonomous Docker container perimeter (DOCKER-USER chain)
    configure_docker_perimeter
    log_info "Target host prerequisites, Docker, and perimeter isolation verified."
}
