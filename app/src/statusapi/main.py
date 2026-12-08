"""status-api: a small service that runs synthetic checks against upstream dependencies.

Typical production use: a platform team deploys it next to business services and
alerts on `statusapi_check_up == 0` instead of waiting for users to report outages.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import sys
import time
from contextlib import asynccontextmanager
from dataclasses import dataclass

import httpx
from fastapi import FastAPI, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, Histogram, generate_latest

from statusapi import __version__


class JsonFormatter(logging.Formatter):
    """One JSON object per line - easy to parse in Loki / Log Analytics."""

    def format(self, record: logging.LogRecord) -> str:
        payload = {
            "ts": self.formatTime(record, "%Y-%m-%dT%H:%M:%S%z"),
            "level": record.levelname.lower(),
            "logger": record.name,
            "msg": record.getMessage(),
        }
        payload.update(getattr(record, "extra_fields", {}))
        return json.dumps(payload)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), handlers=[handler], force=True)
log = logging.getLogger("statusapi")

HTTP_REQUESTS = Counter("statusapi_http_requests_total", "HTTP requests served", ["method", "path", "code"])
HTTP_LATENCY = Histogram(
    "statusapi_http_request_duration_seconds", "HTTP request latency", ["method", "path"]
)
CHECKS = Counter("statusapi_checks_total", "Checks executed, by result", ["target", "result"])
CHECK_UP = Gauge("statusapi_check_up", "1 if the last check succeeded", ["target"])
CHECK_LATENCY = Gauge("statusapi_check_duration_seconds", "Duration of the last check", ["target"])


@dataclass(frozen=True)
class Target:
    name: str
    url: str


def parse_targets(raw: str) -> list[Target]:
    """CHECK_TARGETS="name=https://url,name2=https://url2" -> list[Target]."""
    targets = []
    for item in filter(None, (part.strip() for part in raw.split(","))):
        name, sep, url = item.partition("=")
        if not sep or not name or not url.startswith(("http://", "https://")):
            raise ValueError(f"invalid target definition: {item!r}")
        targets.append(Target(name.strip(), url.strip()))
    return targets


async def run_check(client: httpx.AsyncClient, target: Target) -> dict:
    started = time.perf_counter()
    try:
        resp = await client.get(target.url)
        ok = resp.status_code < 500
        detail = f"HTTP {resp.status_code}"
    except httpx.HTTPError as exc:
        ok = False
        detail = type(exc).__name__
    duration = time.perf_counter() - started
    # Counter feeds the SLO (rate() sees every failure); the gauge only shows the latest state.
    CHECKS.labels(target.name, "success" if ok else "failure").inc()
    CHECK_UP.labels(target.name).set(1 if ok else 0)
    CHECK_LATENCY.labels(target.name).set(duration)
    return {"target": target.name, "ok": ok, "detail": detail, "duration_s": round(duration, 4)}


def create_app(transport: httpx.AsyncBaseTransport | None = None) -> FastAPI:
    targets = parse_targets(os.getenv("CHECK_TARGETS", ""))
    timeout = float(os.getenv("CHECK_TIMEOUT_SECONDS", "3"))
    for t in targets:  # export 0 for both results so ratios exist before the first failure
        for result in ("success", "failure"):
            CHECKS.labels(t.name, result)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        app.state.client = httpx.AsyncClient(timeout=timeout, transport=transport)
        log.info("started", extra={"extra_fields": {"version": __version__, "targets": len(targets)}})
        yield
        await app.state.client.aclose()

    app = FastAPI(title="status-api", version=__version__, lifespan=lifespan)

    @app.middleware("http")
    async def metrics_middleware(request: Request, call_next):
        started = time.perf_counter()
        response = await call_next(request)
        route = request.scope.get("route")
        path = route.path if route else "unmatched"  # avoid label cardinality explosion
        HTTP_LATENCY.labels(request.method, path).observe(time.perf_counter() - started)
        HTTP_REQUESTS.labels(request.method, path, str(response.status_code)).inc()
        return response

    @app.get("/healthz")
    async def healthz() -> dict:
        """Liveness: the process is up. Never depends on upstreams."""
        return {"status": "ok"}

    @app.get("/readyz")
    async def readyz() -> dict:
        return {"status": "ready"}

    @app.get("/api/v1/version")
    async def version() -> dict:
        return {"version": __version__, "commit": os.getenv("GIT_SHA", "unknown")}

    @app.get("/api/v1/checks")
    async def checks(response: Response) -> dict:
        results = await asyncio.gather(*(run_check(app.state.client, t) for t in targets))
        healthy = all(r["ok"] for r in results)
        if not healthy:
            response.status_code = 503
        log.info("checks", extra={"extra_fields": {"healthy": healthy, "results": results}})
        return {"healthy": healthy, "results": results}

    @app.get("/metrics")
    async def metrics() -> Response:
        return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)

    return app


app = create_app()
