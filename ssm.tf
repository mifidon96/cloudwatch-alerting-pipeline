# NOTE: The actual webhook URL value is NOT stored here.
# After running terraform apply, set the value manually via AWS CLI:
#
#   aws ssm put-parameter \
#     --name "/cloudwatch-alerting/slack-webhook-url" \
#     --value "https://hooks.slack.com/services/YOUR/WEBHOOK/URL" \
#     --type SecureString \
#     --overwrite \
#     --region eu-west-2
#
# This keeps secrets out of state files and version control.

resource "aws_ssm_parameter" "slack_webhook_url" {
  name        = var.slack_webhook_ssm_param
  description = "Slack incoming webhook URL for CloudWatch alarm notifications."
  type        = "SecureString"

  # Placeholder - overwrite with real value via CLI after apply (see note above)
  value = "PLACEHOLDER_SET_VIA_CLI"

  lifecycle {
    # Prevent Terraform from overwriting the real value on subsequent applies
    ignore_changes = [value]
  }
}
