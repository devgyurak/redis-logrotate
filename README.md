# Redis Logrotate

Redis 공식 기본 Docker 이미지를 기반으로 Redis 로그 파일을 매일 00:00에 압축 로테이션하고, 365일이 지난 압축 로그를 삭제하는 구성입니다. master/replica + Sentinel 구성과 단독(standalone) 실행을 모두 지원합니다.

기본 Redis 이미지는 `redis:8.2.11`이며, `.env`의 `REDIS_VERSION`으로 변경할 수 있습니다.

`8.2`는 Redis Open Source의 Extended(장기 지원) 릴리스로, 보안/치명적 버그 수정이 2030-09-01까지 제공됩니다. `8.4`, `8.6`, `8.8` 등 중간 minor 버전은 다음 minor 출시 후 6개월만 지원됩니다. ([Redis 버전 정책](https://redis.io/docs/latest/operate/oss_and_stack/install/version-mgmt/))

## 실행

```sh
cp .env.example .env
# .env의 REDIS_PASSWORD 값을 변경하세요.
docker compose up -d --build
```

## 동작 방식

- 베이스 이미지: `redis:8.2.11` (`REDIS_VERSION`으로 변경 가능)
- 로컬 이미지 태그: `redis-logrotate:8.2.11`
- `redis-master` 1개, `redis-replica` 1개, `redis-sentinel` 3개로 실행됩니다.
- Sentinel은 `mymaster`라는 이름으로 master를 감시하며 quorum은 `2`입니다.
- Redis 로그는 각 컨테이너의 `/var/log/redis/redis-server.log`에 기록됩니다.
- Sentinel 로그는 각 Sentinel 컨테이너의 `/var/log/redis/sentinel.log`에 기록됩니다.
- 각 컨테이너 내부 cron이 `Asia/Seoul` 시간대 기준 매일 00:00에 logrotate를 강제 실행합니다.
- 로테이션된 로그는 날짜가 붙은 gzip 파일로 압축됩니다.
- `rotate 365`와 `maxage 365`로 1년이 지난 로테이션 로그를 삭제합니다.
- `REDIS_PASSWORD` 환경 변수가 없으면 Redis 컨테이너가 시작되지 않습니다.
- Redis Stream은 기본 Redis 기능이므로 별도 모듈 없이 사용할 수 있습니다.
- Redis와 Sentinel 모두 healthcheck가 설정되어 있습니다.
- Sentinel은 Sentinel 간 통신을 위해 자체 인증 없이 `26379` 포트를 엽니다. Redis 데이터 노드는 `REDIS_PASSWORD` 인증을 필수로 사용합니다.

## 단독(standalone) 실행: replica/Sentinel 없이 logrotate만 사용

`REDIS_REPLICAOF`를 지정하지 않으면 replica 설정 없이 단독 master로 실행됩니다. Sentinel도 띄우지 않으면 됩니다.

`docker run` 예시:

```sh
docker run -d --name redis \
  --restart unless-stopped \
  -p 6379:6379 \
  -e TZ=Asia/Seoul \
  -e REDIS_PASSWORD=<change-this-password> \
  -v redis-data:/data \
  -v redis-logs:/var/log/redis \
  <DOCKERHUB_USERNAME>/redis-logrotate:8.2.11
```

Compose 예시:

```yaml
services:
  redis:
    image: <DOCKERHUB_USERNAME>/redis-logrotate:8.2.11
    restart: unless-stopped
    environment:
      TZ: Asia/Seoul
      REDIS_PASSWORD: ${REDIS_PASSWORD:?REDIS_PASSWORD is required}
    ports:
      - "6379:6379"
    volumes:
      - redis-data:/data
      - redis-logs:/var/log/redis

volumes:
  redis-data:
  redis-logs:
```

`REDIS_PASSWORD`는 단독 실행에서도 필수입니다. 로그 정책(매일 00:00 gzip, 365일 보관)은 동일하게 적용됩니다.

## 설정 변경

다른 Redis 공식 버전을 사용하려면 `.env`에서 변경합니다.

```env
REDIS_VERSION=8.2.11
```

로컬 이미지 이름을 바꾸려면 `IMAGE_NAME`을 변경합니다.

```env
IMAGE_NAME=redis-logrotate
```

00:00 기준 시간대를 바꾸려면 `TZ` 값을 변경합니다.

```env
TZ=Asia/Seoul
```

## 멀티 서버 배포

Sentinel 또는 Redis 노드를 서로 다른 서버에 배치하면 Docker 내부 service name 대신 각 서버에서 접근 가능한 IP 또는 DNS를 사용해야 합니다.

예시:

```text
10.0.0.10  redis-master
10.0.0.11  redis-replica
10.0.0.21  redis-sentinel-1
10.0.0.22  redis-sentinel-2
10.0.0.23  redis-sentinel-3
```

master 서버:

```env
REDIS_MASTER_PORT=6379
REDIS_MASTER_ANNOUNCE_HOST=10.0.0.10
REDIS_MASTER_ANNOUNCE_PORT=6379
```

```sh
docker compose up -d --build redis-master
```

replica 서버:

```env
REDIS_REPLICAOF=10.0.0.10
REDIS_REPLICAOF_PORT=6379
REDIS_REPLICA_PORT=6379
REDIS_REPLICA_ANNOUNCE_HOST=10.0.0.11
REDIS_REPLICA_ANNOUNCE_PORT=6379
```

```sh
docker compose up -d --build redis-replica
```

Sentinel 1 서버:

```env
SENTINEL_MASTER_HOST=10.0.0.10
SENTINEL_MASTER_PORT=6379
SENTINEL_QUORUM=2
REDIS_SENTINEL_1_PORT=26379
REDIS_SENTINEL_1_ANNOUNCE_HOST=10.0.0.21
REDIS_SENTINEL_1_ANNOUNCE_PORT=26379
```

```sh
docker compose up -d --build redis-sentinel-1
```

Sentinel 2, 3 서버에서는 각각 `redis-sentinel-2`, `redis-sentinel-3` 서비스를 실행하고, `REDIS_SENTINEL_2_ANNOUNCE_HOST`, `REDIS_SENTINEL_3_ANNOUNCE_HOST`를 해당 서버의 IP 또는 DNS로 설정하세요.

방화벽에서는 아래 통신이 가능해야 합니다.

- Redis master/replica: `6379`
- Sentinel 간 통신: `26379`
- Sentinel에서 Redis master/replica로 접근: `6379`
- replica에서 master로 접근: `6379`

port binding은 외부 접속 경로를 열고, announce 설정은 Sentinel과 클라이언트가 사용할 실제 주소를 알려줍니다. 멀티 서버에서는 둘을 같은 호스트 IP/DNS와 포트로 맞추는 것이 중요합니다.

## 확인

```sh
docker compose ps
docker compose exec redis-master redis-cli -a "$REDIS_PASSWORD" ping
docker compose exec redis-replica redis-cli -a "$REDIS_PASSWORD" role
docker compose exec redis-sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
docker compose exec redis-master ls -lah /var/log/redis
docker compose exec redis-master logrotate -d /etc/logrotate.d/redis
```

## Redis Stream 확인

```sh
docker compose exec redis-master redis-cli -a "$REDIS_PASSWORD" XADD mystream '*' event login user alice
docker compose exec redis-master redis-cli -a "$REDIS_PASSWORD" XREAD COUNT 1 STREAMS mystream 0
```

## Sentinel Failover 확인

```sh
docker compose stop redis-master
docker compose exec redis-sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
docker compose exec redis-replica redis-cli -a "$REDIS_PASSWORD" role
```

## Docker Hub 자동 배포

`main` 브랜치에 push하면 GitHub Actions가 이미지를 빌드하고 Docker Hub에 push합니다.

GitHub 저장소의 `Settings > Secrets and variables > Actions`에 아래 시크릿을 등록하세요.

- `DOCKERHUB_USERNAME`: Docker Hub 사용자명
- `DOCKERHUB_TOKEN`: Docker Hub Access Token

Redis 버전을 바꿔 배포하려면 GitHub Actions variable에 아래 값을 등록하거나 수정하세요. 없으면 기본값 `8.2.11`을 사용합니다.

```text
REDIS_VERSION=8.2.11
```

기본 Docker Hub 이미지 이름은 아래와 같습니다.

```text
DOCKERHUB_USERNAME/redis-logrotate
```

push되는 태그는 Redis 버전과 커밋 SHA 기준으로 생성됩니다.

- `8.2.11`
- `sha-<커밋 SHA>`

## 운영 주의 사항

- `8.6.x` 이상에서 저장한 데이터(`dump.rdb`, RDB 형식 v13)는 `8.2.x`에서 읽을 수 없습니다. `8.6.3` 이미지로 운영하던 서버를 `8.2.11`로 바꾸면 `Can't handle RDB format version 13` 오류로 기동에 실패합니다.
  - 캐시 용도처럼 데이터를 버려도 되면 data 볼륨을 비우고 다시 실행하세요.
  - 데이터를 유지해야 하면 애플리케이션에서 다시 적재하거나, `8.6` 이상 버전을 계속 사용하세요.
- Sentinel failover 후 원래 master를 다시 띄우면 약 10~15초 동안 master로 떠 있다가 Sentinel에 의해 replica로 전환됩니다. 클라이언트는 Sentinel을 통해 master 주소를 조회해야 합니다.
