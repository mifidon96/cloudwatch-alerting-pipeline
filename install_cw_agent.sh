#!/usr/bin/env bash
# =============================================================================
# install_cw_agent.sh
# Standalone script to install and verify the CloudWatch agent.
# Useful for running on existing instances without full bootstrap.
#
# Linux upskill coverage:
#   - systemctl service management
#   - journalctl log inspection
#   - RPM-based package install (Amazon Linux / SLES)
#   - curl for metadata API and file download
#   - Process inspection with ps and grep
# =============================================================================

set -euo pipefail

# ── Colours for terminal output ───────────────────────────────────────────────

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

pass() { echo -e "${GREEN}[PASS]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
fail() { echo -e "${RED}[FAIL]${NC} $*"; }

# ── Root check ────────────────────────────────────────────────────────────────

if [[ $EUID -ne 0 ]]; then
    fail "This script must be run as root. Use: sudo $0"
    exit 1
fi

# ── Check if already installed ────────────────────────────────────────────────

echo "=== CloudWatch Agent Install Check ==="

if command -v amazon-cloudwatch-agent-ctl &>/dev/null; then
    pass "CloudWatch agent binary found: $(which amazon-cloudwatch-agent-ctl)"
    ALREADY_INSTALLED=true
else
    warn "CloudWatch agent not found. Proceeding with install..."
    ALREADY_INSTALLED=false
fi

# ── Install if needed ─────────────────────────────────────────────────────────

if [ "$ALREADY_INSTALLED" = false ]; then
    if [ -f /etc/os-release ]; then
        # shellcheck disable=SC1091
        source /etc/os-release
    fi

    case "${ID:-}" in
        amzn)
            echo "Detected Amazon Linux. Installing via yum..."
            yum install -y amazon-cloudwatch-agent
            ;;
        sles)
            echo "Detected SLES. Downloading RPM..."
            curl -fsSL https://s3.amazonaws.com/amazoncloudwatch-agent/suse/amd64/latest/amazon-cloudwatch-agent.rpm \
                -o /tmp/cw-agent.rpm
            rpm -Uvh /tmp/cw-agent.rpm
            rm -f /tmp/cw-agent.rpm
            ;;
        ubuntu|debian)
            echo "Detected Ubuntu/Debian. Downloading DEB..."
            curl -fsSL https://s3.amazonaws.com/amazoncloudwatch-agent/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb \
                -o /tmp/cw-agent.deb
            dpkg -i /tmp/cw-agent.deb
            rm -f /tmp/cw-agent.deb
            ;;
        *)
            fail "Unsupported OS: ${ID:-unknown}. Install manually."
            exit 1
            ;;
    esac

    pass "CloudWatch agent installed."
fi

echo ""
echo "=== Systemd Service Status ==="

# ── Check systemd service ─────────────────────────────────────────────────────

SERVICE="amazon-cloudwatch-agent"

if systemctl list-unit-files | grep -q "$SERVICE"; then
    pass "systemd unit file found."

    if systemctl is-enabled --quiet "$SERVICE"; then
        pass "Service is enabled (will start on boot)."
    else
        warn "Service is NOT enabled. Enabling now..."
        systemctl enable "$SERVICE"
    fi

    if systemctl is-active --quiet "$SERVICE"; then
        pass "Service is currently ACTIVE."
    else
        warn "Service is NOT running. Attempting start..."
        systemctl start "$SERVICE"
        sleep 3
        if systemctl is-active --quiet "$SERVICE"; then
            pass "Service started successfully."
        else
            fail "Service failed to start. Check logs:"
            journalctl -u "$SERVICE" --no-pager -n 30
            exit 1
        fi
    fi
else
    warn "systemd unit file not found. The agent may need to be configured first."
    echo "Run: /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -s -c file:/path/to/config.json"
fi

echo ""
echo "=== Process Verification ==="

if ps aux | grep -v grep | grep -q "amazon-cloudwatch-agent"; then
    pass "amazon-cloudwatch-agent process is running:"
    ps aux | grep -v grep | grep "amazon-cloudwatch-agent" | head -5
else
    fail "No amazon-cloudwatch-agent process found."
fi

echo ""
echo "=== Recent Logs (last 20 lines) ==="

AGENT_LOG="/opt/aws/amazon-cloudwatch-agent/logs/amazon-cloudwatch-agent.log"

if [ -f "$AGENT_LOG" ]; then
    tail -20 "$AGENT_LOG"
else
    echo "Log file not found at $AGENT_LOG"
    echo "Try: journalctl -u $SERVICE -n 20 --no-pager"
    journalctl -u "$SERVICE" -n 20 --no-pager 2>/dev/null || true
fi

echo ""
echo "=== IAM Role Check ==="

ROLE=$(curl -sf --max-time 3 http://169.254.169.254/latest/meta-data/iam/security-credentials/ 2>/dev/null || echo "")
if [ -n "$ROLE" ]; then
    pass "IAM role attached: $ROLE"
else
    warn "No IAM role found via metadata API. The agent needs CloudWatchAgentServerPolicy."
fi

echo ""
pass "Check complete. Metrics should appear in CloudWatch > CWAgent namespace within ~5 minutes."
