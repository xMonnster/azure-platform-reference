import httpx
import pytest
from fastapi.testclient import TestClient

from statusapi.main import create_app, parse_targets


def fake_upstream(request: httpx.Request) -> httpx.Response:
    if request.url.host == "down.example":
        raise httpx.ConnectError("boom", request=request)
    if request.url.host == "broken.example":
        return httpx.Response(502)
    return httpx.Response(200, json={"ok": True})


@pytest.fixture
def client(monkeypatch):
    def _make(targets: str) -> TestClient:
        monkeypatch.setenv("CHECK_TARGETS", targets)
        return TestClient(create_app(transport=httpx.MockTransport(fake_upstream)))

    return _make


def test_parse_targets():
    assert [t.name for t in parse_targets("a=https://a.example, b=http://b.example")] == ["a", "b"]
    assert parse_targets("") == []


@pytest.mark.parametrize("raw", ["no-equals", "x=ftp://bad", "=https://no-name"])
def test_parse_targets_rejects_garbage(raw):
    with pytest.raises(ValueError):
        parse_targets(raw)


def test_healthz_does_not_depend_on_upstreams(client):
    with client("down=https://down.example") as c:
        assert c.get("/healthz").json() == {"status": "ok"}


def test_checks_all_healthy(client):
    with client("api=https://api.example") as c:
        resp = c.get("/api/v1/checks")
    assert resp.status_code == 200
    assert resp.json()["healthy"] is True


def test_checks_degraded_returns_503(client):
    with client("api=https://api.example,db=https://down.example,gw=https://broken.example") as c:
        resp = c.get("/api/v1/checks")
    body = resp.json()
    assert resp.status_code == 503
    assert {r["target"]: r["ok"] for r in body["results"]} == {"api": True, "db": False, "gw": False}


def test_metrics_exposed(client):
    with client("api=https://api.example") as c:
        c.get("/api/v1/checks")
        text = c.get("/metrics").text
    assert 'statusapi_check_up{target="api"} 1.0' in text
    assert "statusapi_http_requests_total" in text
    assert 'statusapi_checks_total{result="success",target="api"}' in text
    assert 'statusapi_checks_total{result="failure",target="api"} 0.0' in text
