variable "aws_region" {
  description = "AWS region to deploy resources into."
  type        = string
  default     = "eu-west-2"
}

variable "environment" {
  description = "Deployment environment (dev / staging / prod)."
  type        = string
  default     = "dev"
}

variable "lambda_function_name" {
  description = "Name of the Lambda function."
  type        = string
  default     = "sns-alert-handler"
}

variable "sns_topic_name" {
  description = "Name of the SNS topic that receives CloudWatch alarm notifications."
  type        = string
  default     = "cloudwatch-alarm-notifications"
}

variable "slack_webhook_ssm_param" {
  description = "SSM Parameter Store path for the Slack incoming webhook URL (SecureString)."
  type        = string
  default     = "/cloudwatch-alerting/slack-webhook-url"
}

variable "lambda_timeout" {
  description = "Lambda function timeout in seconds."
  type        = number
  default     = 30
}

variable "lambda_memory_mb" {
  description = "Lambda function memory allocation in MB."
  type        = number
  default     = 128
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention period for Lambda logs (days)."
  type        = number
  default     = 14
}

# ── Alarm thresholds ──────────────────────────────────────────────────────────

variable "cpu_alarm_threshold" {
  description = "CPU utilisation percentage to trigger the ALARM state."
  type        = number
  default     = 80
}

variable "cpu_alarm_evaluation_periods" {
  description = "Number of consecutive periods CPU must breach threshold before alarming."
  type        = number
  default     = 3
}

variable "cpu_alarm_period_seconds" {
  description = "CloudWatch evaluation period length in seconds."
  type        = number
  default     = 300
}

variable "disk_alarm_threshold" {
  description = "Disk used percentage to trigger the ALARM state."
  type        = number
  default     = 85
}

variable "memory_alarm_threshold" {
  description = "Memory used percentage to trigger the ALARM state."
  type        = number
  default     = 85
}

# ── EC2 instance targeting ────────────────────────────────────────────────────

variable "monitored_instance_id" {
  description = "EC2 instance ID to attach CloudWatch alarms to (e.g. your lab t2.micro)."
  type        = string
  default     = ""
}

variable "monitored_instance_name" {
  description = "Human-readable name for the monitored instance (used in alarm names)."
  type        = string
  default     = "lab-instance"
}
