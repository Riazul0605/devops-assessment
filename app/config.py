import os
from dataclasses import dataclass

@dataclass(frozen=True)
class Settings:
    app_version: str = os.getenv("APP_VERSION", "1.0.0")
    environment: str = os.getenv("ENVIRONMENT", "local")
    log_level: str = os.getenv("LOG_LEVEL", "INFO").upper()
    port: int = int(os.getenv("PORT", "8080"))

settings = Settings()
