# backend image; build from the repository root
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
WORKDIR /srv

COPY ai_backend/requirements.txt .
# pytest is only for development
RUN sed '/^pytest==/d' requirements.txt | python -m pip install --only-binary=:all: -r /dev/stdin

COPY ai_backend/app app
COPY ai_backend/data/catalog/roles.json data/catalog/roles.json

# the release build fills ai_backend/models; usage records still need mounted storage
COPY ai_backend/models models
RUN useradd --system --no-create-home app && chown -R app data models
USER app

EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s \
  CMD python -c "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:%s/health' % (os.environ.get('PORT') or '8000'), timeout=4)"
CMD ["sh", "-c", "exec fastapi run app/main.py --host 0.0.0.0 --port ${PORT:-8000}"]
