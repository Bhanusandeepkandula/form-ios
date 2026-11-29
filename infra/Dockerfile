# FORM API image. Build from the repository root:
#   docker build -f infra/Dockerfile -t form-api .
FROM python:3.13-slim AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN groupadd --system app && useradd --system --gid app --home-dir /app --shell /usr/sbin/nologin app

WORKDIR /app/backend
COPY backend/requirements.txt ./requirements.txt
# Optional extra CA for TLS-intercepting build proxies, passed as a BuildKit secret so it never lands in a layer:
#   docker build --secret id=extra_ca,src=/path/ca.crt -f infra/Dockerfile .
RUN --mount=type=secret,id=extra_ca,required=false \
    if [ -s /run/secrets/extra_ca ]; then export PIP_CERT=/run/secrets/extra_ca; fi; \
    pip install -r requirements.txt

# The app reads prompts and the food seed from the repository layout: /app/prompts, /app/contracts.
COPY prompts /app/prompts
COPY contracts /app/contracts
COPY backend/app ./app
COPY backend/alembic ./alembic
COPY backend/alembic.ini ./alembic.ini
COPY backend/scripts ./scripts

RUN mkdir -p /app/backend/.data/media && chown -R app:app /app/backend/.data
USER app

EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=5 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2).status == 200 else 1)"

# Migrate, then serve. With several replicas, run `alembic upgrade head` as a one-off job instead.
CMD ["sh", "-c", "alembic upgrade head && exec uvicorn app.main:create_app --factory --host 0.0.0.0 --port 8000 --workers ${WEB_CONCURRENCY:-2} --proxy-headers --forwarded-allow-ips='*'"]
