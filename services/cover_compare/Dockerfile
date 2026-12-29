# syntax=docker/dockerfile:1
# check=error=true

# Production image for the cover-compare sidecar (see docs/INTEGRATIONS.md's
# Phase 3 addendum). Deps baked in at build time, no bind mounts, no
# --reload — see Dockerfile.dev for local development instead. Single
# stage: every dependency (fastapi/uvicorn/opencv-python-headless/numpy/
# python-multipart) ships a prebuilt manylinux wheel, so unlike the Rails
# app's own multi-stage Dockerfile there's no compiler/build-only tooling
# to discard afterward.

FROM python:3.13-slim

WORKDIR /app
ENV PYTHONUNBUFFERED=1

# Current Debian security fixes on top of whatever the python:3.12-slim tag's
# digest last shipped; the weekly no-cache build (build.yml) reruns this.
RUN apt-get update -qq && \
    apt-get upgrade -y --no-install-recommends && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

COPY requirements.txt .
# pip goes once it has installed the libraries: nothing here uses it at run time,
# and the libraries bundled inside it (msgpack, setuptools, urllib3) carry CVEs
# that Dependabot can't fix, since they aren't in requirements.txt.
RUN pip install --no-cache-dir -r requirements.txt && \
    pip uninstall -y --root-user-action=ignore pip

COPY app.py .

# Run as a non-root user, same reasoning as the Rails app's own Dockerfile.
RUN groupadd --system --gid 1000 compare && \
    useradd compare --uid 1000 --gid 1000 --create-home --shell /bin/bash
USER 1000:1000

EXPOSE 8000

CMD ["python", "-m", "uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]
