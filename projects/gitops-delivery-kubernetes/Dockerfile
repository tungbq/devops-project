FROM python:3.13-alpine
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION PYTHONUNBUFFERED=1
# The service uses only the standard library, so the package manager is not needed
RUN apk upgrade --no-cache -q && python -m pip uninstall -y -q pip
WORKDIR /app
COPY app/server.py .
USER 10001
EXPOSE 8000
CMD ["python", "server.py"]
