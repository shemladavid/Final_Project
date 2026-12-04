"""Measure response time (median, p95) of the running thin web slice, for
the interim report's §5 Resources section.

Usage:
    python scripts/measure_latency.py [--base-url http://127.0.0.1:8000] [--n 50]
"""

import argparse
import json
import statistics
import time
import urllib.request


def timed_request(url: str, method: str = "GET", payload: dict | None = None) -> float:
    body = None
    headers = {}
    if payload is not None:
        body = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    start = time.perf_counter()
    with urllib.request.urlopen(req) as resp:
        resp.read()
    return (time.perf_counter() - start) * 1000


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base-url", default="http://127.0.0.1:8000")
    parser.add_argument("--n", type=int, default=50)
    args = parser.parse_args()

    deck = {"cards": [{"name": "Dark Magician", "section": "main", "quantity": 1}], "top_k": 10}

    cases = [
        ("GET /health", "GET", f"{args.base_url}/health", None),
        ("GET /cards/search", "GET", f"{args.base_url}/cards/search?q=Dragon&limit=20", None),
        ("POST /decks/recommendations", "POST", f"{args.base_url}/decks/recommendations", deck),
    ]

    for name, method, url, payload in cases:
        samples = [timed_request(url, method, payload) for _ in range(args.n)]
        samples.sort()
        median = statistics.median(samples)
        p95 = statistics.quantiles(samples, n=100)[94]
        print(f"{name}: median={median:.1f} ms  p95={p95:.1f} ms  min={samples[0]:.1f}  max={samples[-1]:.1f}  (n={args.n})")


if __name__ == "__main__":
    main()
