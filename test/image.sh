#!/bin/bash
# The published image, used the way the README says: test/image.sh <image>
set -euo pipefail
image="$1"; w="$(mktemp -d)"; id="rcimg$$"
trap 'docker rm -fv $id-pg $id-serve >/dev/null 2>&1 || true; rm -rf "$w"' EXIT
check() { docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$w:/backups:ro" "$image" "$@"; }

docker run --rm "$image" --version
docker run -d --name $id-pg -e POSTGRES_PASSWORD=x postgres:16 >/dev/null
for _ in $(seq 120); do docker exec $id-pg pg_isready -q -h 127.0.0.1 && break; sleep .5; done
docker exec $id-pg psql -q -U postgres -c "create table t as select generate_series(1,5000) n"
docker exec $id-pg pg_dump -Fc -U postgres postgres > "$w/good.dump"
head -c 9000 "$w/good.dump" > "$w/cut.dump"
docker exec $id-pg pg_dump -U postgres postgres | gzip > "$w/good.sql.gz"

check file /backups/good.dump
check file /backups/good.sql.gz
status=0; check file /backups/cut.dump || status=$?
[ "$status" = 1 ] || { echo "a cut dump must exit 1, not $status"; exit 1; }

# the nightly loop runs on schedule, and stops when it is told to
docker run -d --name $id-serve -v /var/run/docker.sock:/var/run/docker.sock -e RESTORECHECK_CONFIG='
schedule = "* * * * *"
timezone = "America/Bogota"
[storage]
endpoint = "http://127.0.0.1:9"
bucket = "b"
access_key = "k"
secret_key = "s"
[[backup]]
name = "shop"
prefix = "x"' "$image" >/dev/null
# through a file: "docker logs | grep -q" dies of a broken pipe now and then
for _ in $(seq 150); do docker logs $id-serve > "$w/log" 2>&1; grep -q UNCHECKED "$w/log" && break; sleep .5; done
cat "$w/log"; grep -q UNCHECKED "$w/log"
start=$SECONDS; docker stop -t 9 $id-serve >/dev/null; [ $((SECONDS - start)) -lt 8 ] || { echo "serve ignored the stop signal"; exit 1; }
echo "all good"
