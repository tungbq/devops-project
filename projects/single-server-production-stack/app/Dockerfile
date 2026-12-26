FROM python:3.13-alpine
ENV PYTHONUNBUFFERED=1
WORKDIR /app
COPY requirements.txt .
# Remove the package manager once the dependencies are in
RUN apk upgrade --no-cache -q && pip install --no-cache-dir -r requirements.txt && pip uninstall -y -q pip
COPY main.py .
USER 10001
EXPOSE 8000
CMD ["python", "main.py"]
