.PHONY: test lint up down monitoring
test:
	pytest --cov=app --cov-report=term-missing
lint:
	ruff check app tests
	shellcheck scripts/system_health.sh
up:
	docker compose up -d --build
monitoring:
	docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d --build
down:
	docker compose -f docker-compose.yml -f docker-compose.monitoring.yml down
