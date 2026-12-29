FROM python:3.13-alpine
RUN apk upgrade --no-cache && pip install --no-cache-dir "psycopg[binary]>=3.2,<4" && pip uninstall -y pip
COPY traffic.py /traffic.py
USER nobody
ENTRYPOINT ["python", "-u", "/traffic.py"]
