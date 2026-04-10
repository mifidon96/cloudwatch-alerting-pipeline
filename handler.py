"""
sns_alert_handler.py
Receives CloudWatch Alarm state changes via SNS and posts a formatted
message to Slack using a webhook URL stored in SSM Parameter Store.
"""

import json
import os
import urllib.request
import urllib.error
import boto3
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)

SLACK_WEBHOOK_PARAM = os.environ.get("SLACK_WEBHOOK_PARAM", "/cloudwatch-alerting/slack-webhook-url")
AWS_REGION = os.environ.get("AWS_REGION", "eu-west-2")


def get_slack_webhook_url() -> str:
    """Fetch the Slack webhook URL from SSM Parameter Store (SecureString)."""
    ssm = boto3.client("ssm", region_name=AWS_REGION)
    response = ssm.get_parameter(Name=SLACK_WEBHOOK_PARAM, WithDecryption=True)
    return response["Parameter"]["Value"]


def parse_alarm(message: dict) -> dict:
    """
    Extract the relevant fields from a CloudWatch Alarm SNS message.
    Returns a simplified dict for Slack formatting.
    """
    return {
        "alarm_name": message.get("AlarmName", "Unknown Alarm"),
        "description": message.get("AlarmDescription", "No description provided."),
        "state": message.get("NewStateValue", "UNKNOWN"),
        "previous_state": message.get("OldStateValue", "UNKNOWN"),
        "reason": message.get("NewStateReason", "No reason provided."),
        "region": message.get("Region", AWS_REGION),
        "account_id": message.get("AWSAccountId", "Unknown"),
        "timestamp": message.get("StateChangeTime", "Unknown"),
        "metric_name": message.get("Trigger", {}).get("MetricName", "Unknown"),
        "namespace": message.get("Trigger", {}).get("Namespace", "Unknown"),
    }


def build_slack_payload(alarm: dict) -> dict:
    """
    Build a structured Slack Block Kit message payload.
    Colour-codes the header bar based on alarm state.
    """
    state_config = {
        "ALARM":             {"emoji": ":red_circle:",    "color": "#E53E3E"},
        "OK":                {"emoji": ":large_green_circle:", "color": "#38A169"},
        "INSUFFICIENT_DATA": {"emoji": ":yellow_circle:", "color": "#D69E2E"},
    }
    cfg = state_config.get(alarm["state"], {"emoji": ":white_circle:", "color": "#718096"})

    return {
        "attachments": [
            {
                "color": cfg["color"],
                "blocks": [
                    {
                        "type": "header",
                        "text": {
                            "type": "plain_text",
                            "text": f"{cfg['emoji']} CloudWatch Alarm: {alarm['state']}",
                        },
                    },
                    {
                        "type": "section",
                        "fields": [
                            {"type": "mrkdwn", "text": f"*Alarm*\n{alarm['alarm_name']}"},
                            {"type": "mrkdwn", "text": f"*State change*\n{alarm['previous_state']} → {alarm['state']}"},
                            {"type": "mrkdwn", "text": f"*Metric*\n{alarm['namespace']} / {alarm['metric_name']}"},
                            {"type": "mrkdwn", "text": f"*Region*\n{alarm['region']}"},
                        ],
                    },
                    {
                        "type": "section",
                        "text": {
                            "type": "mrkdwn",
                            "text": f"*Description*\n{alarm['description']}",
                        },
                    },
                    {
                        "type": "section",
                        "text": {
                            "type": "mrkdwn",
                            "text": f"*Reason*\n{alarm['reason']}",
                        },
                    },
                    {
                        "type": "context",
                        "elements": [
                            {
                                "type": "mrkdwn",
                                "text": f"Account: `{alarm['account_id']}` | Time: {alarm['timestamp']}",
                            }
                        ],
                    },
                ],
            }
        ]
    }


def post_to_slack(webhook_url: str, payload: dict) -> None:
    """POST the Slack payload using urllib (no external dependencies)."""
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        webhook_url,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            logger.info("Slack response: %s %s", resp.status, resp.read().decode())
    except urllib.error.HTTPError as e:
        logger.error("Slack HTTP error: %s %s", e.code, e.read().decode())
        raise
    except urllib.error.URLError as e:
        logger.error("Slack URL error: %s", e.reason)
        raise


def lambda_handler(event: dict, context) -> dict:
    """
    Entry point. Processes each SNS record in the event.
    SNS can batch multiple records in a single invocation.
    """
    logger.info("Received event: %s", json.dumps(event))

    webhook_url = get_slack_webhook_url()

    for record in event.get("Records", []):
        sns_message_str = record.get("Sns", {}).get("Message", "{}")

        try:
            sns_message = json.loads(sns_message_str)
        except json.JSONDecodeError:
            logger.warning("Non-JSON SNS message received: %s", sns_message_str)
            continue

        alarm = parse_alarm(sns_message)
        logger.info("Parsed alarm: %s", json.dumps(alarm))

        payload = build_slack_payload(alarm)
        post_to_slack(webhook_url, payload)
        logger.info("Slack notification sent for alarm: %s", alarm["alarm_name"])

    return {"statusCode": 200, "body": "Notifications sent"}
