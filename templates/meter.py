#!/usr/bin/python3
"""Publish AWS Lightsail UTC-month network totals to the private subscription."""
import json
import math
import os
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path

REGION = "@@REGION@@"
INSTANCE = "@@INSTANCE_NAME@@"
TOTAL = @@QUOTA_BYTES@@
CONFIG_DIR = Path("/etc/clash-subscription")


def atomic_write(path, content):
    previous = path.stat() if path.exists() else None
    fd, name = tempfile.mkstemp(dir=path.parent, prefix=".traffic-")
    try:
        with os.fdopen(fd, "w") as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        if previous is not None:
            os.chmod(name, previous.st_mode & 0o777)
            os.chown(name, previous.st_uid, previous.st_gid)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def update(client, now, header, state):
    now = now.astimezone(timezone.utc)
    start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    counts = {}
    for metric in ("NetworkIn", "NetworkOut"):
        response = client.get_instance_metric_data(
            instanceName=INSTANCE, metricName=metric, period=3600,
            startTime=start, endTime=now, unit="Bytes", statistics=["Sum"])
        points = response["metricData"]
        if not points and (now - start).total_seconds() >= 900:
            raise ValueError(f"No current-month {metric} data; retaining previous snapshot")
        values = [p["sum"] for p in points]
        if any(not math.isfinite(n) or n < 0 for n in values):
            raise ValueError(f"Invalid {metric} total")
        counts[metric] = round(sum(values))
    snapshot = {
        "source": "AWS Lightsail NetworkIn + NetworkOut (Sum)",
        "instance": INSTANCE, "region": REGION,
        "month": start.strftime("%Y-%m"), "updated_at": now.isoformat(),
        "network_in_bytes": counts["NetworkIn"],
        "network_out_bytes": counts["NetworkOut"],
        "used_bytes": sum(counts.values()), "total_bytes": TOTAL,
    }
    value = (f'Subscription-Userinfo "upload={counts["NetworkOut"]}; '
             f'download={counts["NetworkIn"]}; total={TOTAL}; expire=0"\n')
    atomic_write(state, json.dumps(snapshot, indent=2) + "\n")
    atomic_write(header, value)
    return snapshot


def main():
    import boto3
    from botocore.config import Config

    credentials = json.loads((CONFIG_DIR / "traffic-credentials.json").read_text())
    client = boto3.client(
        "lightsail", region_name=REGION,
        aws_access_key_id=credentials["access_key_id"],
        aws_secret_access_key=credentials["secret_access_key"],
        config=Config(connect_timeout=10, read_timeout=30,
                      retries={"mode": "standard", "max_attempts": 3}))
    snapshot = update(client, datetime.now(timezone.utc),
                      CONFIG_DIR / "traffic-header.caddy",
                      CONFIG_DIR / "traffic-state.json")
    subprocess.run(["systemctl", "kill", "--kill-whom=main", "--signal=USR1",
                    "clash-subscription.service"], check=True)
    print(f'{snapshot["month"]}: {snapshot["used_bytes"]} / {TOTAL} bytes')


if __name__ == "__main__":
    main()
