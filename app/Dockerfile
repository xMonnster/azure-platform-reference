# syntax=docker/dockerfile:1.7
# --- build stage: resolve deps with uv into a venv ---
FROM python:3.15-slim AS build
COPY --from=ghcr.io/astral-sh/uv:0.5 /uv /usr/local/bin/uv
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PROJECT_ENVIRONMENT=/opt/venv
WORKDIR /src
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project
COPY src ./src
RUN uv sync --frozen --no-dev --no-editable

# --- runtime stage: no compiler, no package manager, non-root ---
FROM python:3.15-slim AS runtime
ARG GIT_SHA=unknown
ENV PATH="/opt/venv/bin:$PATH" PYTHONUNBUFFERED=1 GIT_SHA=${GIT_SHA}
# Pull in Debian security fixes newer than the base image, and drop pip/setuptools:
# the app never installs anything at runtime, and pip vendors its own (often outdated) libraries.
RUN apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && rm -rf /var/lib/apt/lists/* \
 && python -m pip uninstall -y pip setuptools \
 && useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
COPY --from=build /opt/venv /opt/venv
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD python -c "import urllib.request,sys; urllib.request.urlopen('http://127.0.0.1:8080/healthz')" || exit 1
ENTRYPOINT ["uvicorn", "statusapi.main:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
