from prometheus_client import Counter, Histogram, generate_latest, CONTENT_TYPE_LATEST
from starlette.responses import Response

REQUESTS = Counter("http_requests_total", "Total HTTP requests", ["method", "path", "status"])
ERRORS = Counter("http_errors_total", "HTTP error responses", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "HTTP request latency", ["method", "path"],
                    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10))

def metrics_response():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
