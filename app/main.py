import asyncio
import logging
import signal
import time
from contextlib import asynccontextmanager
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from app.config import settings
from app.logging_config import configure_logging
from app.metrics import REQUESTS, ERRORS, LATENCY, metrics_response

configure_logging()
logger = logging.getLogger("devops-assessment")
shutdown_event = asyncio.Event()

@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info("application_starting")
    yield
    logger.info("application_shutting_down")

app = FastAPI(title="DevOps Assessment API", version=settings.app_version, lifespan=lifespan)

@app.middleware("http")
async def observe_requests(request: Request, call_next):
    if request.url.path == "/metrics":
        return await call_next(request)
    started = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    except Exception:
        logger.exception("unhandled_request_exception")
        return JSONResponse({"detail": "Internal server error"}, status_code=500)
    finally:
        path = request.url.path
        elapsed = time.perf_counter() - started
        REQUESTS.labels(request.method, path, str(status)).inc()
        LATENCY.labels(request.method, path).observe(elapsed)
        if status >= 400:
            ERRORS.labels(request.method, path, str(status)).inc()
        logger.info("request_completed", extra={
            "request_path": path, "method": request.method,
            "status_code": status, "duration_seconds": round(elapsed, 6)
        })

@app.get("/")
async def root():
    return {"message": "Hello from DevOps Task!", "status": "running", "version": settings.app_version}

@app.get("/health")
async def health():
    return {"status": "healthy", "environment": settings.environment}

@app.get("/metrics", include_in_schema=False)
async def metrics():
    return metrics_response()

@app.get("/error-test", include_in_schema=False)
async def error_test():
    return JSONResponse({"detail": "intentional test error"}, status_code=500)

def install_signal_handlers():
    def handle_sigterm(*_):
        logger.info("sigterm_received")
        shutdown_event.set()
    signal.signal(signal.SIGTERM, handle_sigterm)
    signal.signal(signal.SIGINT, handle_sigterm)
