ARG REDIS_IMAGE=redis:8.2.11
FROM ${REDIS_IMAGE}

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends cron logrotate tzdata \
    && rm -rf /var/lib/apt/lists/*

COPY redis.conf /usr/local/etc/redis/redis.conf
COPY logrotate.d/redis /etc/logrotate.d/redis
COPY cron.d/logrotate /etc/cron.d/logrotate
COPY entrypoint.sh /usr/local/bin/redis-logrotate-entrypoint.sh

RUN chmod 0644 /etc/logrotate.d/redis /etc/cron.d/logrotate \
    && chmod +x /usr/local/bin/redis-logrotate-entrypoint.sh

ENTRYPOINT ["redis-logrotate-entrypoint.sh"]
CMD ["redis-server", "/usr/local/etc/redis/redis.conf"]
