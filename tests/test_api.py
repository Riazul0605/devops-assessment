from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)

def test_root_contract():
    response = client.get("/")
    assert response.status_code == 200
    assert response.json()["message"] == "Hello from DevOps Task!"
    assert response.json()["status"] == "running"
    assert "version" in response.json()

def test_health():
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json()["status"] == "healthy"

def test_metrics_exposes_prometheus_metrics():
    client.get("/")
    response = client.get("/metrics")
    assert response.status_code == 200
    assert "http_requests_total" in response.text
    assert "http_request_duration_seconds" in response.text
