FROM alpine:3.23
RUN apk upgrade --no-cache && apk add --no-cache pgbouncer
COPY pgbouncer.ini /etc/pgbouncer/pgbouncer.ini
COPY --chmod=755 start.sh /start.sh
RUN adduser -S -H pooler && mkdir -p /etc/pgbouncer/route && chown -R pooler /etc/pgbouncer
USER pooler
EXPOSE 6432
ENTRYPOINT ["/start.sh"]
