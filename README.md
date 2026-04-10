# cloudwatch-alerting-pipeline

A serverless alerting pipeline that monitors EC2 Linux instances and delivers
formatted Slack notifications when CloudWatch alarms breach configured thresholds.

Built to demonstrate: **AWS (CloudWatch, SNS, Lambda, SSM, IAM)** · **Terraform IaC** · **Python 3.11** · **Linux administration** · **Bash scripting** · **systemd service management**

---

## Architecture

```
EC2 (Linux)
    │  metrics (CPU, memory, disk via CWAgent)
    ▼
CloudWatch Alarm ──triggers──▶ SNS Topic ──invokes──▶ Lambda (Python)
                                                            │
                                    ┌───────────────────────┤
                                    ▼                       ▼
                             CloudWatch Logs         Slack Webhook
                             (Lambda output)         (formatted alert)
```

All AWS resources are Terraform-managed. Secrets are stored in SSM Parameter Store
as SecureString (not in Terraform state or environment variables).

---

## Alarms

| Alarm | Metric | Threshold | Namespace |
|-------|--------|-----------|-----------|
| CPU high | CPUUtilization | ≥ 80% (3 periods) | AWS/EC2 |
| Disk high | disk_used_percent | ≥ 85% | CWAgent |
| Memory high | mem_used_percent | ≥ 85% | CWAgent |
| Lambda errors | Errors | > 0 | AWS/Lambda |

CPU uses the built-in EC2 namespace (no agent needed). Disk and memory require
the CloudWatch agent to be installed and running as a systemd service.

---

## Prerequisites

- AWS account with a t2.micro EC2 lab instance
- Terraform >= 1.5.0
- AWS CLI configured (`aws configure`)
- Slack workspace with an [incoming webhook](https://api.slack.com/messaging/webhooks) URL
- IAM permissions: Lambda, CloudWatch, SNS, SSM, IAM

---

## Deployment

### 1. Clone and configure

```bash
git clone https://github.com/mifidon96/cloudwatch-alerting-pipeline.git
cd cloudwatch-alerting-pipeline
```

Create a `terraform/terraform.tfvars` file (gitignored):

```hcl
monitored_instance_id   = "i-0abc123456789"
monitored_instance_name = "lab-instance"
environment             = "dev"
aws_region              = "eu-west-2"
```

### 2. Deploy infrastructure

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

### 3. Set the Slack webhook URL in SSM

The SSM parameter is created with a placeholder value. Overwrite it with the
real webhook URL (this keeps secrets out of the state file):

```bash
aws ssm put-parameter \
  --name "/cloudwatch-alerting/slack-webhook-url" \
  --value "https://hooks.slack.com/services/YOUR/WEBHOOK/URL" \
  --type SecureString \
  --overwrite \
  --region eu-west-2
```

### 4. Install the CloudWatch agent on EC2

SSH into the instance and run:

```bash
sudo ./scripts/bootstrap.sh
```

This installs the CloudWatch agent, writes the config, and starts the systemd service.
Memory and disk metrics appear in CloudWatch within ~5 minutes.

### 5. Test the pipeline end-to-end

```bash
./scripts/test_alarm.sh lab-instance-cpu-high-dev eu-west-2
```

This sets the alarm to ALARM state, waits, then resets to OK — without needing
to breach an actual metric threshold. Check Slack for both notifications.

---

## Project Structure

```
cloudwatch-alerting-pipeline/
├── terraform/
│   ├── main.tf           # Provider, backend config
│   ├── variables.tf      # All input variables with defaults
│   ├── outputs.tf        # Key resource ARNs and names
│   ├── cloudwatch.tf     # Metric alarms + Lambda log group
│   ├── sns.tf            # SNS topic, subscription, Lambda permission
│   ├── lambda.tf         # Lambda function, zip packaging, IAM role
│   └── ssm.tf            # SSM parameter placeholder
├── lambda/
│   ├── handler.py        # SNS event parser → Slack POST (stdlib only)
│   └── requirements.txt  # No external dependencies needed
├── scripts/
│   ├── bootstrap.sh      # Full EC2 setup: install agent + start service
│   ├── install_cw_agent.sh  # Standalone agent install + systemd verify
│   └── test_alarm.sh     # E2E pipeline test via set-alarm-state
├── config/
│   └── cloudwatch-agent-config.json  # CPU, memory, disk, log collection
└── docs/
    └── architecture.png
```

---

## Lambda — how it works

`handler.py` receives an SNS event, which may contain one or more records.
For each record it:

1. Parses the JSON-encoded CloudWatch alarm state change message
2. Fetches the Slack webhook URL from SSM Parameter Store (SecureString, decrypted at runtime)
3. Builds a Block Kit message with colour-coded header (red = ALARM, green = OK)
4. POSTs to Slack using `urllib` — no external dependencies, no Lambda layer needed

The Lambda IAM role has least-privilege access: only `ssm:GetParameter` on the
specific parameter path and `kms:Decrypt` on the SSM KMS key.

---

## Linux / systemd coverage

The `scripts/` directory covers several Linux administration concepts:

| Concept | Where |
|---------|-------|
| Detecting OS from `/etc/os-release` | `bootstrap.sh`, `install_cw_agent.sh` |
| RPM package install (`yum`, `rpm -Uvh`) | both scripts |
| `systemctl enable/start/is-active` | `install_cw_agent.sh` |
| `journalctl` log inspection | `install_cw_agent.sh` |
| EC2 metadata API (`curl 169.254.x`) | both scripts |
| `ps aux \| grep` process verification | `install_cw_agent.sh` |
| `set -euo pipefail` bash safety | all scripts |
| Exit code handling and idempotency | `bootstrap.sh` |

---

## IAM permissions summary

**Lambda execution role:**

| Permission | Resource | Why |
|------------|----------|-----|
| `logs:CreateLogGroup/Stream/PutEvents` | Lambda log group | Basic execution |
| `ssm:GetParameter` | `/cloudwatch-alerting/slack-webhook-url` | Fetch webhook URL |
| `kms:Decrypt` | `alias/aws/ssm` | Decrypt SecureString |

**SNS topic policy:**

| Permission | Principal | Why |
|------------|-----------|-----|
| `sns:Publish` | `cloudwatch.amazonaws.com` | Allow alarms to publish |

---

## Viewing Lambda logs

```bash
# Stream logs live
aws logs tail /aws/lambda/sns-alert-handler-dev --follow --region eu-west-2

# Last 50 log events
aws logs get-log-events \
  --log-group-name /aws/lambda/sns-alert-handler-dev \
  --log-stream-name $(aws logs describe-log-streams \
    --log-group-name /aws/lambda/sns-alert-handler-dev \
    --order-by LastEventTime --descending \
    --query 'logStreams[0].logStreamName' --output text) \
  --region eu-west-2
```

---

## Teardown

```bash
cd terraform
terraform destroy
```

The SSM parameter, Lambda function, SNS topic, CloudWatch alarms, and IAM role
are all removed. The CloudWatch agent on EC2 is not affected.

---

## Interview talking points

- **Why SNS over EventBridge?** SNS is simpler for single-destination alarm routing.
  EventBridge makes more sense when you need filtering rules or multiple targets.
- **Why SSM over environment variables?** Secrets in env vars are visible in the Lambda
  console and can leak via logs. SSM SecureString with KMS encryption is the AWS-recommended
  pattern for Lambda secrets.
- **Why `ignore_changes` on the SSM resource?** Terraform would overwrite the real webhook
  URL with the placeholder on every apply. `lifecycle.ignore_changes` prevents that while
  keeping the resource tracked in state.
- **Why `treat_missing_data = notBreaching`?** If the CloudWatch agent stops reporting
  (instance stopped, agent crashed), we don't want false ALARM notifications. Real gaps
  in reporting would surface separately via a health check alarm.

---

## Related repos

- [aws-iam-audit](https://github.com/mifidon96/aws-iam-audit) — Python/boto3 IAM auditing
- [terraform-aws-lambda](https://github.com/mifidon96/terraform-aws-lambda) — reusable Lambda Terraform module
