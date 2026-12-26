FROM python:3.13-alpine
RUN apk upgrade --no-cache && pip uninstall -y pip
COPY server.py /server.py
USER 65534
EXPOSE 8080
ENTRYPOINT ["python", "-u", "/server.py"]
