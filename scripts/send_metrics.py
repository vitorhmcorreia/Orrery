#!/usr/bin/env python3
"""Sends gauges to an OpenTelemetry collector: send_metrics.py NAME=VALUE[:UNIT] ...

The address comes from ORRERY_OTLP, such as http://127.0.0.1:4318. Without it nothing is sent.
"""

import json
import os
import socket
import sys
import time
import urllib.request


def gauge(text: str, now: str) -> dict[str, object]:
    name, _, rest = text.partition("=")
    value, _, unit = rest.partition(":")
    point = {"timeUnixNano": now, "asDouble": float(value)}
    return {"name": name, "unit": unit, "gauge": {"dataPoints": [point]}}


def main() -> None:
    address = os.environ.get("ORRERY_OTLP")
    if not address:
        return
    now = str(time.time_ns())
    names = {"service.name": "orrery", "host.name": socket.gethostname().split(".")[0]}
    resource = [{"key": key, "value": {"stringValue": value}} for key, value in names.items()]
    metrics = [gauge(text, now) for text in sys.argv[1:]]
    scope = {"scope": {"name": "orrery-local"}, "metrics": metrics}
    body = {"resourceMetrics": [{"resource": {"attributes": resource}, "scopeMetrics": [scope]}]}
    request = urllib.request.Request(
        f"{address.rstrip('/')}/v1/metrics",
        json.dumps(body).encode(),
        {"Content-Type": "application/json"},
    )
    urllib.request.urlopen(request, timeout=10).close()


if __name__ == "__main__":
    main()
