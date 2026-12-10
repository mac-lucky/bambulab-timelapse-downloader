# One literal decides the interpreter for both stages. It stays spelled out
# rather than coming from an ARG because the shared CI workflow greps the FROM
# lines for a version and would otherwise read back the unexpanded variable.
# 3.14 and not newer: pillow 11, which moviepy pins, has no wheel past it. The
# Alpine release is spelled out too, since it decides the ffmpeg major version.
FROM python:3.14-alpine3.24@sha256:7b597db30a536e6b47356692e0f693f55560653c21f04c610611ed80e02911b2 AS base

# Build stage - Alpine with uv for fast dependency installation
FROM base AS builder

# Pinned: a floating tag here would change the resolver between builds.
COPY --from=ghcr.io/astral-sh/uv:0.13.13@sha256:b22461f453ec935bce4a4c3f81f6a0b108868936a28d19ba268187a561bb27af /uv /bin/uv

WORKDIR /app

# uv.lock, not just pyproject.toml: installing from the loose ranges in
# pyproject resolves whatever is newest at build time, so the image would not
# contain the versions CI tested against with --locked.
COPY pyproject.toml uv.lock ./

ENV UV_PROJECT_ENVIRONMENT=/venv \
    UV_PYTHON=/usr/local/bin/python3 \
    UV_PYTHON_DOWNLOADS=never \
    UV_LINK_MODE=copy \
    UV_COMPILE_BYTECODE=1

# --no-install-project skips building the script's own wheel, which is what
# makes it safe to copy only the two files above.
RUN uv sync --locked --no-dev --no-install-project

# Runtime stage
FROM base

# apk upgrade first: the digest-pinned base can lag Alpine package fixes, and
# upgrading at build picks them up without waiting for a base-image rebuild.
# ffmpeg is needed for moviepy.
# PKG_REFRESH is new on every CI build, so this RUN never comes from the layer cache.
ARG PKG_REFRESH
RUN apk upgrade --no-cache && apk add --no-cache ffmpeg

# Set working directory
WORKDIR /app

# Copy virtual environment and application from builder
COPY --from=builder /venv /venv
COPY timelapse_downloader.py /app/

# Set environment path
ENV PATH="/venv/bin:$PATH"

# Create non-root user
RUN addgroup -g 1000 appgroup && \
    adduser -u 1000 -G appgroup -s /bin/sh -D appuser && \
    chown -R appuser:appgroup /app

# Switch to non-root user
USER appuser

# Set default environment variables (can be overridden at runtime)
ENV FTP_HOST=192.168.1.1 \
    FTP_PORT=990 \
    FTP_USER=bblp \
    FTP_PASS=12345678 \
    REMOTE_FOLDER=timelapse \
    LOCAL_FOLDER=/timelapse \
    DELETE_FILES=false \
    CRON_SCHEDULE='*/5 * * * *'

# Run application
ENTRYPOINT ["/venv/bin/python", "-u", "timelapse_downloader.py"]
