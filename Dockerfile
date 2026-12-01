# Imagem de produção: backend FastAPI + front já compilado em app/web.
# Funciona em x86_64 e ARM (Oracle Ampere A1).
FROM python:3.12-slim-trixie

# Cliente do PostgreSQL (pg_dump) para o backup semanal (RNF03).
# O do Debian trixie é a versão 17, que também faz dump de servidores 16.
RUN apt-get update \
    && apt-get install -y --no-install-recommends postgresql-client \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/astral-sh/uv:0.11.28 /uv /usr/local/bin/uv

ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=0 \
    PYTHONUNBUFFERED=1 \
    PATH="/app/.venv/bin:$PATH"

WORKDIR /app

# Dependências primeiro (camada reaproveitada enquanto o uv.lock não muda).
COPY pyproject.toml uv.lock .python-version ./
RUN uv sync --locked --no-dev --no-install-project

COPY alembic.ini ./
COPY alembic ./alembic
COPY app ./app

# Usuário sem privilégios; /data guarda logo e backups (volume persistente).
RUN useradd --create-home --uid 1000 casasopa \
    && mkdir -p /data/uploads /data/backups \
    && chown -R casasopa:casasopa /data
USER casasopa

ENV UPLOADS_DIR=/data/uploads \
    BACKUP_DIR=/data/backups

EXPOSE 8000

# Aplica as migrations e sobe o servidor.
# --proxy-headers: lê o IP real do cliente que o Caddy repassa (usado no bloqueio de login).
# Confiar em qualquer IP de proxy é seguro aqui porque a porta 8000 não é publicada:
# só o Caddy, na rede interna do Docker, alcança o app.
CMD ["sh", "-c", "alembic upgrade head && exec uvicorn app.main:app --host 0.0.0.0 --port 8000 --proxy-headers --forwarded-allow-ips='*'"]
