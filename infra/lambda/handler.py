import json
import os
import uuid
from datetime import datetime, timezone

import boto3

dynamodb = boto3.resource("dynamodb")
s3 = boto3.client("s3")


def lambda_handler(event, context):
    table = dynamodb.Table(os.environ["TABLE_NAME"])
    bucket = os.environ["BUCKET_NAME"]

    for record in event.get("Records", []):
        raw = record["Sns"]["Message"]
        try:
            alarm = json.loads(raw)
        except ValueError:
            alarm = {"AlarmName": "unknown", "NewStateReason": raw}

        incident = {
            "id": str(uuid.uuid4()),
            "alarm_name": alarm.get("AlarmName", "unknown"),
            "state": alarm.get("NewStateValue", "UNKNOWN"),
            "reason": alarm.get("NewStateReason", ""),
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }

        table.put_item(Item=incident)
        s3.put_object(
            Bucket=bucket,
            Key="incidents/" + incident["id"] + ".json",
            Body=json.dumps(incident, indent=2).encode("utf-8"),
            ContentType="application/json",
        )

    return {"statusCode": 200}
