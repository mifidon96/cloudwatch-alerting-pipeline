# ── Package the Lambda zip from source ───────────────────────────────────────

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda/handler.py"
  output_path = "${path.module}/../lambda/handler.zip"
}

# ── Lambda function ───────────────────────────────────────────────────────────

resource "aws_lambda_function" "alert_handler" {
  function_name    = "${var.lambda_function_name}-${var.environment}"
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  handler          = "handler.lambda_handler"
  runtime          = "python3.11"
  role             = aws_iam_role.lambda_exec.arn
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory_mb

  environment {
    variables = {
      SLACK_WEBHOOK_PARAM = var.slack_webhook_ssm_param
      AWS_ACCOUNT_ID      = data.aws_caller_identity.current.account_id
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.lambda_basic_execution,
    aws_cloudwatch_log_group.lambda_logs,
  ]
}

# ── IAM role ──────────────────────────────────────────────────────────────────

resource "aws_iam_role" "lambda_exec" {
  name = "${var.lambda_function_name}-exec-role-${var.environment}"

  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# Attach the AWS managed policy for basic Lambda execution (CloudWatch Logs write)
resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# Least-privilege inline policy: SSM read for the webhook URL only
resource "aws_iam_role_policy" "lambda_ssm_read" {
  name = "ssm-read-slack-webhook"
  role = aws_iam_role.lambda_exec.id

  policy = data.aws_iam_policy_document.lambda_ssm_read.json
}

data "aws_iam_policy_document" "lambda_ssm_read" {
  statement {
    sid    = "ReadSlackWebhookParam"
    effect = "Allow"

    actions = [
      "ssm:GetParameter",
    ]

    resources = [
      "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${var.slack_webhook_ssm_param}",
    ]
  }

  statement {
    sid    = "DecryptSSMSecureString"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
    ]

    # Restrict to the account's default SSM KMS key
    resources = [
      "arn:aws:kms:${var.aws_region}:${data.aws_caller_identity.current.account_id}:key/alias/aws/ssm",
    ]
  }
}
