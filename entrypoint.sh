#!/bin/sh
set -eu

if [ -n "${TZ:-}" ] && [ -f "/usr/share/zoneinfo/$TZ" ]; then
    ln -snf "/usr/share/zoneinfo/$TZ" /etc/localtime
    echo "$TZ" > /etc/timezone
fi

mkdir -p /data /var/log/redis
touch /var/log/redis/redis-server.log
chown -R redis:redis /data /var/log/redis

if [ "${1:-}" = "redis-server" ]; then
    if [ -z "${REDIS_PASSWORD:-}" ]; then
        echo "ERROR: REDIS_PASSWORD environment variable is required." >&2
        exit 1
    fi

    set -- "$@" --requirepass "$REDIS_PASSWORD" --masterauth "$REDIS_PASSWORD"

    if [ -n "${REDIS_ANNOUNCE_HOST:-}" ]; then
        set -- "$@" \
            --replica-announce-ip "$REDIS_ANNOUNCE_HOST" \
            --replica-announce-port "${REDIS_ANNOUNCE_PORT:-6379}"
    fi

    if [ -n "${REDIS_REPLICAOF:-}" ]; then
        set -- "$@" --replicaof "$REDIS_REPLICAOF" "${REDIS_REPLICAOF_PORT:-6379}"
    fi
fi

if [ "${1:-}" = "redis-sentinel" ]; then
    if [ -z "${REDIS_PASSWORD:-}" ]; then
        echo "ERROR: REDIS_PASSWORD environment variable is required." >&2
        exit 1
    fi

    sentinel_config="${2:-/data/sentinel.conf}"
    sentinel_master_name="${SENTINEL_MASTER_NAME:-mymaster}"
    sentinel_master_host="${SENTINEL_MASTER_HOST:-redis-master}"
    sentinel_master_port="${SENTINEL_MASTER_PORT:-6379}"
    sentinel_quorum="${SENTINEL_QUORUM:-2}"

    cat > "$sentinel_config" <<EOF
port 26379
bind 0.0.0.0
protected-mode no
dir /data
daemonize no
supervised no
logfile /var/log/redis/sentinel.log

sentinel resolve-hostnames yes
sentinel announce-hostnames yes
sentinel monitor $sentinel_master_name $sentinel_master_host $sentinel_master_port $sentinel_quorum
sentinel auth-pass $sentinel_master_name $REDIS_PASSWORD
sentinel down-after-milliseconds $sentinel_master_name ${SENTINEL_DOWN_AFTER_MS:-5000}
sentinel failover-timeout $sentinel_master_name ${SENTINEL_FAILOVER_TIMEOUT_MS:-60000}
sentinel parallel-syncs $sentinel_master_name ${SENTINEL_PARALLEL_SYNCS:-1}
EOF

    if [ -n "${SENTINEL_ANNOUNCE_HOST:-}" ]; then
        {
            echo "sentinel announce-ip $SENTINEL_ANNOUNCE_HOST"
            echo "sentinel announce-port ${SENTINEL_ANNOUNCE_PORT:-26379}"
        } >> "$sentinel_config"
    fi

    chown redis:redis "$sentinel_config"
fi

/usr/sbin/cron

exec docker-entrypoint.sh "$@"
