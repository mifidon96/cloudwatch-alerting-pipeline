#!/usr/bin/env bash
# =============================================================================
# test_alarm.sh
# Manually trigger and reset CloudWatch alarms to test the SNS → Lambda → Slack
# pipeline end-to-end WITHOUT needing to actually breach a metric threshold.
#
# Usage:
#   chmod +x test_alarm.sh
#   ./test_alarm.sh [alarm-name] [region]
#
# Examples:
#   ./test_alarm.sh lab-instance-cpu-high-dev eu-west-2
#   ./test_alarm.sh                             # uses defaults below
#
# Prerequisites:
#   - AWS CLI configured with permissions: cloudwatch:SetAlarmState,
#     cloudwatch:DescribeAlarms
# =============================================================================

set -euo pipefail

# ── Config (override with CLI args) ──────────────────────────────────────────

ALARM_NAME="${1:-lab-instance-cpu-high-dev}"
REGION="${2:-eu-west-2}"
SLEEP_BETWEEN=10  # seconds between ALARM and OK states

# ── Helper ────────────────────────────────────────────────────────────────────

log() { echo "[$(date '+%H:%M:%S')] $*"; }

check_aws_cli() {
    if ! command -v aws &>/dev/null; then
        echo "ERROR: AWS CLI not found. Install it first."
        echo "  Amazon Linux: sudo yum install -y awscli"
        echo "  Pip:          pip install awscli"
        exit 1
    fi
}

# ── Verify alarm exists ───────────────────────────────────────────────────────

check_alarm_exists() {
    log "Checking alarm exists: $ALARM_NAME in $REGION..."
    RESULT=$(aws cloudwatch describe-alarms \
        --alarm-names "$ALARM_NAME" \
        --region "$REGION" \
        --query "MetricAlarms[0].AlarmName" \
        --output text 2>/dev/null || echo "None")

    if [ "$RESULT" = "None" ] || [ -z "$RESULT" ]; then
        echo "ERROR: Alarm '$ALARM_NAME' not found in region $REGION."
        echo ""
        echo "Available alarms:"
        aws cloudwatch describe-alarms \
            --region "$REGION" \
            --query "MetricAlarms[].AlarmName" \
            --output table 2>/dev/null || echo "(could not list alarms - check AWS credentials)"
        exit 1
    fi

    log "Alarm found: $RESULT"
}

# ── Get current state ─────────────────────────────────────────────────────────

get_alarm_state() {
    aws cloudwatch describe-alarms \
        --alarm-names "$ALARM_NAME" \
        --region "$REGION" \
        --query "MetricAlarms[0].StateValue" \
        --output text
}

# ── Set alarm state ───────────────────────────────────────────────────────────

set_alarm_state() {
    local STATE="$1"
    local REASON="$2"

    log "Setting alarm to $STATE..."
    aws cloudwatch set-alarm-state \
        --alarm-name "$ALARM_NAME" \
        --state-value "$STATE" \
        --state-reason "$REASON" \
        --region "$REGION"

    log "State set to $STATE."
}

# ── Main ──────────────────────────────────────────────────────────────────────

check_aws_cli
check_alarm_exists

echo ""
echo "========================================"
echo " CloudWatch Alarm Pipeline E2E Test"
echo "========================================"
echo " Alarm : $ALARM_NAME"
echo " Region: $REGION"
echo ""

INITIAL_STATE=$(get_alarm_state)
log "Initial alarm state: $INITIAL_STATE"

# Step 1: Trigger ALARM state → should fire SNS → Lambda → Slack
echo ""
log "STEP 1: Triggering ALARM state..."
set_alarm_state "ALARM" "Manual test trigger via test_alarm.sh at $(date -u '+%Y-%m-%dT%H:%M:%SZ')"

echo ""
log "Waiting ${SLEEP_BETWEEN}s before checking Slack and resetting to OK..."
log "Check your Slack channel now for the ALARM notification."
sleep "$SLEEP_BETWEEN"

# Step 2: Reset to OK state → should fire another SNS notification
echo ""
log "STEP 2: Resetting to OK state..."
set_alarm_state "OK" "Manual reset via test_alarm.sh at $(date -u '+%Y-%m-%dT%H:%M:%SZ')"

echo ""
log "Waiting ${SLEEP_BETWEEN}s before final check..."
log "Check your Slack channel now for the OK notification."
sleep "$SLEEP_BETWEEN"

# Step 3: Confirm final state
FINAL_STATE=$(get_alarm_state)
echo ""
echo "========================================"
log "Test complete."
log "Initial state : $INITIAL_STATE"
log "Final state   : $FINAL_STATE"
echo ""
echo "If Slack notifications were received for both ALARM and OK:"
echo "  ✓ CloudWatch alarm → SNS routing works"
echo "  ✓ SNS → Lambda invocation works"
echo "  ✓ Lambda → Slack webhook works"
echo "  ✓ IAM permissions are correct"
echo ""
echo "If nothing appeared in Slack:"
echo "  1. Check Lambda logs:"
echo "     aws logs tail /aws/lambda/sns-alert-handler-dev --follow --region $REGION"
echo "  2. Check SNS subscription is confirmed:"
echo "     aws sns list-subscriptions-by-topic --topic-arn <SNS_ARN> --region $REGION"
echo "  3. Check SSM parameter has real webhook URL (not placeholder):"
echo "     aws ssm get-parameter --name /cloudwatch-alerting/slack-webhook-url --with-decryption --region $REGION"
echo "========================================"
