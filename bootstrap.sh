#!/usr/bin/env bash
# =============================================================================
# bootstrap.sh
# Idempotent setup script for an Amazon Linux 2 / SLES EC2 lab instance.
# Installs and configures the CloudWatch agent, then verifies it is running
# as a systemd service.
#
# Usage:
#   chmod +x bootstrap.sh
#   sudo ./bootstrap.sh
#
# Requirements:
#   - Instance must have an IAM role with CloudWatchAgentServerPolicy attached
#   - The cloudwatch-agent-config.json must be present in the same directory
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/../config/cloudwatch-agent-config.json"
CW_AGENT_CONFIG_DEST="/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json"
LOG_FILE="/var/log/bootstrap.log"

# ── Logging ───────────────────────────────────────────────────────────────────

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

# ── Detect OS ─────────────────────────────────────────────────────────────────

detect_os() {
    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        source /etc/os-release
        echo "$ID"
    else
        echo "unknown"
    fi
}

OS=$(detect_os)
log "Detected OS: $OS"

# ── Check IAM role is attached ────────────────────────────────────────────────

check_iam_role() {
    log "Checking for attached IAM role..."
    if curl -sf --max-time 3 http://169.254.169.254/latest/meta-data/iam/info > /dev/null; then
        ROLE_NAME=$(curl -sf http://169.254.169.254/latest/meta-data/iam/security-credentials/ 2>/dev/null || echo "none")
        log "IAM role attached: $ROLE_NAME"
    else
        log "WARNING: No IAM role detected. CloudWatch agent will not be able to publish metrics."
        log "Attach an IAM role with CloudWatchAgentServerPolicy before running."
    fi
}

check_iam_role

# ── Install CloudWatch agent ──────────────────────────────────────────────────

install_cw_agent_amazon_linux() {
    log "Installing CloudWatch agent on Amazon Linux..."

    if command -v amazon-cloudwatch-agent-ctl &>/dev/null; then
        log "CloudWatch agent already installed, skipping download."
        return 0
    fi

    # Amazon Linux 2 / 2023 - use SSM (no download needed if SSM agent is present)
    if yum list installed amazon-cloudwatch-agent &>/dev/null 2>&1; then
        log "Already installed via yum."
    else
        log "Installing via yum..."
        yum install -y amazon-cloudwatch-agent
    fi
}

install_cw_agent_sles() {
    log "Installing CloudWatch agent on SLES..."
    ARCH=$(uname -m)
    CW_RPM_URL="https://s3.amazonaws.com/amazoncloudwatch-agent/suse/amd64/latest/amazon-cloudwatch-agent.rpm"

    if [ "$ARCH" = "aarch64" ]; then
        CW_RPM_URL="https://s3.amazonaws.com/amazoncloudwatch-agent/suse/arm64/latest/amazon-cloudwatch-agent.rpm"
    fi

    if command -v amazon-cloudwatch-agent-ctl &>/dev/null; then
        log "CloudWatch agent already installed, skipping."
        return 0
    fi

    log "Downloading CloudWatch agent RPM..."
    curl -fsSL "$CW_RPM_URL" -o /tmp/amazon-cloudwatch-agent.rpm
    rpm -Uvh /tmp/amazon-cloudwatch-agent.rpm
    rm -f /tmp/amazon-cloudwatch-agent.rpm
    log "CloudWatch agent installed."
}

case "$OS" in
    amzn)   install_cw_agent_amazon_linux ;;
    sles)   install_cw_agent_sles ;;
    *)
        log "Unsupported OS: $OS. Install the CloudWatch agent manually."
        log "See: https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/install-CloudWatch-Agent-on-EC2-Instance.html"
        ;;
esac

# ── Copy agent config ─────────────────────────────────────────────────────────

log "Copying CloudWatch agent config..."

if [ ! -f "$CONFIG_FILE" ]; then
    log "ERROR: Config file not found at $CONFIG_FILE"
    exit 1
fi

mkdir -p "$(dirname "$CW_AGENT_CONFIG_DEST")"
cp "$CONFIG_FILE" "$CW_AGENT_CONFIG_DEST"
log "Config written to $CW_AGENT_CONFIG_DEST"

# ── Start agent via systemd ───────────────────────────────────────────────────

log "Configuring CloudWatch agent with systemd..."

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
    -a fetch-config \
    -m ec2 \
    -s \
    -c "file:${CW_AGENT_CONFIG_DEST}"

log "Enabling amazon-cloudwatch-agent systemd service..."
systemctl enable amazon-cloudwatch-agent
systemctl restart amazon-cloudwatch-agent

# ── Verify service is running ─────────────────────────────────────────────────

log "Verifying service status..."
sleep 5

if systemctl is-active --quiet amazon-cloudwatch-agent; then
    log "SUCCESS: amazon-cloudwatch-agent is running."
    systemctl status amazon-cloudwatch-agent --no-pager | tee -a "$LOG_FILE"
else
    log "ERROR: amazon-cloudwatch-agent failed to start."
    journalctl -u amazon-cloudwatch-agent --no-pager -n 50 | tee -a "$LOG_FILE"
    exit 1
fi

log "Bootstrap complete. Metrics will appear in CloudWatch within ~5 minutes."
log "Namespace: CWAgent | Check: AWS Console > CloudWatch > Metrics > CWAgent"
