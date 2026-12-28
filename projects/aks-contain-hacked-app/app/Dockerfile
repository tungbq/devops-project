FROM python:3.14-alpine@sha256:9d944bbbe74e157fd2489f44c5217fdf29c5edde90a11f1a99626570ae0ce193
# pip goes after its work is done: the app does not need it, and it brings old code along
RUN apk upgrade --no-cache \
 && pip install --no-cache-dir --root-user-action=ignore psycopg[binary]==3.3.11 \
 && pip uninstall --yes --root-user-action=ignore pip
COPY shop.py /app/
# No USER on purpose: many images still start as root, so the cluster has to be the one that says no
CMD ["python", "-u", "/app/shop.py"]
