# ── CloudWatch Log Group for Lambda ──────────────────────────────────────────

resource "aws_cloudwatch_log_group" "lambda_logs" {
  name              = "/aws/lambda/${var.lambda_function_name}-${var.environment}"
  retention_in_days = var.log_retention_days
}

# ── EC2 CPU Utilisation Alarm ─────────────────────────────────────────────────
# Uses the built-in EC2 namespace - no CloudWatch agent required.

resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "${var.monitored_instance_name}-cpu-high-${var.environment}"
  alarm_description   = "EC2 CPU utilisation has exceeded ${var.cpu_alarm_threshold}% for ${var.cpu_alarm_evaluation_periods} consecutive periods."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = var.cpu_alarm_evaluation_periods
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = var.cpu_alarm_period_seconds
  statistic           = "Average"
  threshold           = var.cpu_alarm_threshold
  treat_missing_data  = "notBreaching"

  dimensions = {
    InstanceId = var.monitored_instance_id
  }

  alarm_actions = [aws_sns_topic.alarm_notifications.arn]
  ok_actions    = [aws_sns_topic.alarm_notifications.arn]
}

# ── EC2 Disk Usage Alarm ──────────────────────────────────────────────────────
# Requires the CloudWatch agent to be installed and reporting
# the CWAgent/disk_used_percent metric (configured via cloudwatch-agent-config.json).

resource "aws_cloudwatch_metric_alarm" "disk_high" {
  alarm_name          = "${var.monitored_instance_name}-disk-high-${var.environment}"
  alarm_description   = "Disk utilisation on / has exceeded ${var.disk_alarm_threshold}%."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2
  metric_name         = "disk_used_percent"
  namespace           = "CWAgent"
  period              = 300
  statistic           = "Average"
  threshold           = var.disk_alarm_threshold
  treat_missing_data  = "notBreaching"

  dimensions = {
    InstanceId = var.monitored_instance_id
    path       = "/"
    fstype     = "xfs"  # Amazon Linux 2/2023 default; change to ext4 for Ubuntu
    device     = "xvda1"
  }

  alarm_actions = [aws_sns_topic.alarm_notifications.arn]
  ok_actions    = [aws_sns_topic.alarm_notifications.arn]
}

# ── EC2 Memory Usage Alarm ────────────────────────────────────────────────────
# Requires the CloudWatch agent (memory not reported by default).

resource "aws_cloudwatch_metric_alarm" "memory_high" {
  alarm_name          = "${var.monitored_instance_name}-memory-high-${var.environment}"
  alarm_description   = "Memory utilisation has exceeded ${var.memory_alarm_threshold}%."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2
  metric_name         = "mem_used_percent"
  namespace           = "CWAgent"
  period              = 300
  statistic           = "Average"
  threshold           = var.memory_alarm_threshold
  treat_missing_data  = "notBreaching"

  dimensions = {
    InstanceId = var.monitored_instance_id
  }

  alarm_actions = [aws_sns_topic.alarm_notifications.arn]
  ok_actions    = [aws_sns_topic.alarm_notifications.arn]
}

# ── Lambda Error Rate Alarm ───────────────────────────────────────────────────
# Alarm if the alert handler itself starts failing.

resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "${var.lambda_function_name}-errors-${var.environment}"
  alarm_description   = "Lambda alert handler is producing errors."
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.alert_handler.function_name
  }

  # No SNS action here to avoid infinite loop; review in CloudWatch console
  alarm_actions = []
}
