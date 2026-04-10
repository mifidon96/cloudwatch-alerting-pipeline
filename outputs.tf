output "sns_topic_arn" {
  description = "ARN of the SNS topic that receives CloudWatch alarm notifications."
  value       = aws_sns_topic.alarm_notifications.arn
}

output "lambda_function_arn" {
  description = "ARN of the Lambda alert handler function."
  value       = aws_lambda_function.alert_handler.arn
}

output "lambda_function_name" {
  description = "Name of the Lambda alert handler function."
  value       = aws_lambda_function.alert_handler.function_name
}

output "lambda_iam_role_arn" {
  description = "ARN of the IAM role attached to the Lambda function."
  value       = aws_iam_role.lambda_exec.arn
}

output "cloudwatch_log_group" {
  description = "CloudWatch Log Group for Lambda function output."
  value       = aws_cloudwatch_log_group.lambda_logs.name
}

output "cpu_alarm_name" {
  description = "Name of the CPU utilisation CloudWatch alarm."
  value       = aws_cloudwatch_metric_alarm.cpu_high.alarm_name
}

output "ssm_param_name" {
  description = "SSM Parameter Store path holding the Slack webhook URL."
  value       = var.slack_webhook_ssm_param
  sensitive   = true
}
