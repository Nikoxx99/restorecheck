#!/bin/bash
# End to end: real servers make the dumps, a signing S3 gateway serves them, restorecheck judges them.
# Usage: test/e2e.sh path/to/restorecheck     (needs docker, curl, zstd and python3)
set -euo pipefail
bin="$(realpath "$1")"
w="$(mktemp -d)"; id="rce2e$$"; fails=0
cleanup() { docker rm -fv $id-pg $id-my $id-ma $id-mo $id-s3 $id-mail >/dev/null 2>&1 || true; [ -z "${hook:-}" ] || kill "$hook" 2>/dev/null || true; rm -rf "$w" 2>/dev/null || docker run --rm -v "$w:/w" alpine:3.23 rm -rf /w/s3 >/dev/null 2>&1 || true; }
trap cleanup EXIT
mkdir -p "$w/s3/backups" "$w/dump"

echo "== servers"
docker run -d --name $id-pg -e POSTGRES_PASSWORD=x postgres:16 >/dev/null &
docker run -d --name $id-my -e MYSQL_ROOT_PASSWORD=secret -e MYSQL_DATABASE=shop mysql:8.4 >/dev/null &
docker run -d --name $id-ma -e MARIADB_ROOT_PASSWORD=secret -e MARIADB_DATABASE=shop mariadb:11.4 >/dev/null &
docker run -d --name $id-mo mongo:7.0 >/dev/null &
docker run -d --name $id-s3 -p 127.0.0.1::7070 -e ROOT_ACCESS_KEY=testkey -e ROOT_SECRET_KEY='s3cr3t/+key' -v "$w/s3:/data" ghcr.io/versity/versitygw:latest --port :7070 posix /data >/dev/null &
docker run -d --name $id-mail -p 127.0.0.1::1025 -p 127.0.0.1::8025 axllent/mailpit:latest >/dev/null &
wait
until_ok() { for _ in $(seq 240); do "$@" >/dev/null 2>&1 && return 0; sleep .5; done; echo "never ready: $*"; exit 1; }

d="$w/dump"
make_pg() {
  until_ok docker exec $id-pg pg_isready -h 127.0.0.1
  docker exec -i $id-pg psql -q -U postgres >/dev/null <<'SQL'
CREATE ROLE shop_app LOGIN PASSWORD 'x';
CREATE DATABASE shop OWNER shop_app;
CREATE DATABASE blog;
\c blog
CREATE TABLE posts(id serial PRIMARY KEY, body text);
INSERT INTO posts(body) SELECT md5(g::text) FROM generate_series(1,500) g;
\c shop
CREATE SCHEMA sales;
CREATE TABLE "Customers"(id serial PRIMARY KEY, email text UNIQUE);
CREATE TABLE sales.orders(id serial PRIMARY KEY, customer int REFERENCES "Customers", total numeric, note text);
ALTER TABLE "Customers" OWNER TO shop_app;
INSERT INTO "Customers"(email) SELECT 'c'||g||'@example.com' FROM generate_series(1,2000) g;
INSERT INTO sales.orders(customer,total,note) SELECT 1+g%2000, g, repeat(md5(g::text),4) FROM generate_series(1,20000) g;
CREATE VIEW sales.big AS SELECT * FROM sales.orders WHERE total > 100;
SQL
  docker exec $id-pg pg_dump --format=custom -U postgres shop > "$d/pg.dmp"
  docker exec $id-pg pg_dump --format=tar -U postgres shop > "$d/pg.tar"
  docker exec $id-pg pg_dump -U postgres shop > "$d/pg.sql"
  gzip -k "$d/pg.sql"; zstd -q "$d/pg.sql" -o "$d/pg.sql.zst"
  docker exec $id-pg pg_dumpall -U postgres | gzip > "$d/pg-all.gz"
  docker exec $id-pg createdb -U postgres empty; docker exec $id-pg pg_dump -Fc -U postgres empty > "$d/pg-empty.dmp"
}
rows_sql='CREATE TABLE customers(id int PRIMARY KEY AUTO_INCREMENT, email varchar(80)); INSERT INTO customers(email) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<900) SELECT CONCAT("c",i,"@example.com") FROM n; CREATE TABLE `odd-name``s`(b blob); INSERT INTO `odd-name``s` VALUES (UNHEX("00FF0A5C27")),(NULL);'
make_my() {
  until_ok docker exec $id-my mysqladmin ping -h127.0.0.1 -uroot -psecret --silent
  docker exec $id-my mysql -uroot -psecret shop -e "$rows_sql" 2>/dev/null
  docker exec $id-my mysqldump -uroot -psecret shop > "$d/my.dmp" 2>/dev/null
  docker exec $id-my mysqldump -uroot -psecret --all-databases --single-transaction --quick --lock-tables=false --flush-privileges 2>/dev/null | gzip > "$d/my-all.gz"
}
make_ma() {
  until_ok docker exec $id-ma mariadb-admin ping -h127.0.0.1 -uroot -psecret --silent
  docker exec $id-ma mariadb -uroot -psecret shop -e "$rows_sql"
  docker exec $id-ma mariadb-dump -uroot -psecret shop > "$d/ma.dmp"
  docker exec $id-ma mariadb-dump -uroot -psecret --all-databases --single-transaction --quick --lock-tables=false | gzip > "$d/ma-all.gz"
}
make_mo() {
  until_ok docker exec $id-mo mongosh --quiet --eval 'db.runCommand({ping:1}).ok'
  docker exec $id-mo mongosh --quiet shop --eval 'db.orders.insertMany([...Array(3000).keys()].map(i => ({n: i, note: "x".repeat(50)}))); db.users.insertOne({a: 1}); db.orders.createIndex({n: 1})' >/dev/null
  docker exec $id-mo mongodump --quiet --gzip --archive > "$d/mo.tar.gz"
  docker exec $id-mo sh -c 'mongodump --quiet -o /tmp/dump && tar -C /tmp -cz dump' > "$d/mo-folder.tgz"
}
make_pg & p1=$!; make_my & p2=$!; make_ma & p3=$!; make_mo & p4=$!
wait $p1; wait $p2; wait $p3; wait $p4

echo "== damaged copies"
python3 - "$d" <<'PY'
import sys, pathlib
d = pathlib.Path(sys.argv[1])
cut = lambda src, dst, f: (d/dst).write_bytes((d/src).read_bytes()[:int((d/src).stat().st_size*f)])
cut("pg.dmp", "bad-cut.dmp", .6); cut("pg.sql", "bad-cut.sql", .6); cut("pg-all.gz", "bad-cut.gz", .6)
cut("my.dmp", "bad-cut-my.dmp", .6); cut("mo.tar.gz", "bad-cut-mo.gz", .6)
b = bytearray((d/"pg.dmp").read_bytes()); m = len(b)//2; b[m:m+400] = bytes(400); (d/"bad-flip.dmp").write_bytes(b)
(d/"bad-zero.dmp").write_bytes(b""); (d/"bad-text.dmp").write_text("Access denied for user 'root'\n")
PY

# expect NAME WANTED_STATUS WANTED_TEXT COMMAND...
expect() {
  local name=$1 want=$2 text=$3 out rc=0; shift 3
  out="$("$@" 2>&1)" || rc=$?
  if [ "$rc" = "$want" ] && grep -qF -- "$text" <<<"$out"; then echo "ok    $name"
  else echo "FAIL  $name: status $rc, wanted $want with \"$text\""; echo "$out" | sed 's/^/      /'; return 1; fi
}
echo "== files"
export NO_COLOR=1
pids=()
batch() { expect "$@" & pids+=($!); [ ${#pids[@]} -lt 5 ] || drain; }
drain() { for p in "${pids[@]}"; do wait "$p" || fails=$((fails+1)); done; pids=(); }
batch "postgres custom"      0 "2 tables, 22,000 rows" "$bin" file "$d/pg.dmp"
batch "postgres tar"         0 "2 tables, 22,000 rows" "$bin" file "$d/pg.tar"
batch "postgres sql"         0 "2 tables, 22,000 rows" "$bin" file "$d/pg.sql"
batch "postgres sql gzip"    0 "2 tables, 22,000 rows" "$bin" file "$d/pg.sql.gz"
batch "postgres sql zstd"    0 "2 tables, 22,000 rows" "$bin" file "$d/pg.sql.zst"
batch "postgres all"         0 "3 tables, 22,500 rows" "$bin" file "$d/pg-all.gz"
batch "mysql"                0 "2 tables, 902 rows"    "$bin" file "$d/my.dmp"
batch "mysql all"            0 "2 tables, 902 rows"    "$bin" file "$d/my-all.gz"
batch "mariadb"              0 "2 tables, 902 rows"    "$bin" file "$d/ma.dmp"
batch "mariadb all"          0 "2 tables, 902 rows"    "$bin" file "$d/ma-all.gz"
batch "mongo archive"        0 "2 collections, 3,001 rows" "$bin" file "$d/mo.tar.gz"
batch "mongo folder"         0 "2 collections, 3,001 rows" "$bin" file "$d/mo-folder.tgz"
batch "cut custom dump"      1 "BAD" "$bin" file "$d/bad-cut.dmp"
batch "cut sql"              1 "the dump is cut short" "$bin" file "$d/bad-cut.sql"
batch "cut gzip"             1 "does not unpack" "$bin" file "$d/bad-cut.gz"
batch "cut mysql"            1 "the dump is cut short" "$bin" file "$d/bad-cut-my.dmp"
batch "cut mongo"            1 "BAD" "$bin" file "$d/bad-cut-mo.gz"
batch "overwritten bytes"    1 "BAD" "$bin" file "$d/bad-flip.dmp"
batch "empty file"           1 "the file is empty" "$bin" file "$d/bad-zero.dmp"
batch "an error message"     1 "does not look like" "$bin" file "$d/bad-text.dmp"
batch "empty database"       1 "0 tables" "$bin" file "$d/pg-empty.dmp"
batch "older server image"   2 "newer PostgreSQL" "$bin" file "$d/pg.dmp" --image postgres:14
drain

echo "== bucket"
b="$w/s3/backups"; k="data/coolify/backups/databases/team 1"
python3 - "$w/dump" "$b" "$k" <<'PY'
import sys, os, shutil, time
d, b, k = sys.argv[1:]
for src, dst, age_h in [
    ("bad-cut.dmp", k+"/pg-dump-shop-1767000000-aa.dmp", 2), ("pg.dmp", k+"/pg-dump-shop-1767086400-b+b.dmp", 0),
    ("mo.tar.gz", k+"/mongo-dump-shop-1767086400-cc.tar.gz", 0), ("my.dmp", "old/mysql-dump-shop-1766000000.dmp", 72),
    ("pg.sql", "small/shop-20261229.sql", 2), ("pg.dmp", "small/shop-20261230.dmp", 0)]:
    p = os.path.join(b, dst); os.makedirs(os.path.dirname(p), exist_ok=True); shutil.copyfile(os.path.join(d, src), p)
    t = time.time() - age_h*3600; os.utime(p, (t, t))
PY
port() { docker port "$1" "$2" | head -1 | sed 's/.*://'; }
s3="$(port $id-s3 7070)"; smtp="$(port $id-mail 1025)"; web="$(port $id-mail 8025)"
cat > "$w/hook.py" <<'PY'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s): open(sys.argv[1], "ab").write(s.path.encode()+b" "+s.rfile.read(int(s.headers["content-length"]))+b"\n"); s.send_response(200); s.end_headers()
    def do_GET(s): open(sys.argv[1], "ab").write(b"GET "+s.path.encode()+b"\n"); s.send_response(200); s.end_headers()
    def log_message(*a): pass
h = http.server.HTTPServer(("127.0.0.1", 0), H); open(sys.argv[2], "w").write(str(h.server_port)); h.serve_forever()
PY
python3 "$w/hook.py" "$w/hooks.log" "$w/hook.port" & hook=$!
until_ok test -s "$w/hook.port"; hp="$(cat "$w/hook.port")"
conf() { cat <<TOML
[storage]
endpoint = "http://127.0.0.1:$s3"
region = "us-east-1"
bucket = "backups"
access_key = "testkey"
secret_key = "\$S3_SECRET"
[notify]
slack = "http://127.0.0.1:$hp/$1/slack"
discord = "http://127.0.0.1:$hp/$1/discord"
ping = "http://127.0.0.1:$hp/$1/ping"
[notify.email]
to = "Ana <ana@example.com>, luis@example.com"
from = "restorecheck <backups@example.com>"
server = "smtp://127.0.0.1:$smtp"
TOML
}
export S3_SECRET='s3cr3t/+key'
{ conf good; cat <<TOML
[[backup]]
name = "shop"
prefix = "$k/pg-dump-shop-"
checks = ["select count(*) >= 2000 from \"Customers\"", "select max(total) from sales.orders"]
[[backup]]
name = "events"
prefix = "$k/mongo-dump-shop-"
checks = ["db.orders.countDocuments({n: {\$gt: 10}})"]
TOML
} > "$w/good.toml"
{ conf bad; cat <<TOML
[[backup]]
name = "stale"
prefix = "old/"
[[backup]]
name = "shrunk"
prefix = "small/"
checks = ["select 0"]
[[backup]]
name = "missing"
prefix = "nothing/"
TOML
} > "$w/bad.toml"
one() { expect "$@" || fails=$((fails+1)); }
"$bin" run -c "$w/bad.toml" --json > "$w/bad.json" 2>/dev/null & bad=$!
one "discover"            0 "pg-dump-shop-1767086400-b+b.dmp" "$bin" discover -c "$w/good.toml"
one "good backups"        0 "select max(total) from sales.orders" "$bin" run -c "$w/good.toml"
one "slack heard"         0 "All 2 backups work" grep /good/slack "$w/hooks.log"
one "discord heard"       0 "allowed_mentions" grep /good/discord "$w/hooks.log"
one "ping sent"           0 "GET /good/ping" cat "$w/hooks.log"
one "email delivered"     0 "All 2 backups work" curl -s "http://127.0.0.1:$web/api/v1/messages"
one "email to both"       0 "luis@example.com" curl -s "http://127.0.0.1:$web/api/v1/messages"
wait $bad && rc=0 || rc=$?
one "bad status"          0 "1" echo "$rc"
one "stale"               0 "the newest backup is 3 days old" cat "$w/bad.json"
one "shrunk"              0 "it shrank from" cat "$w/bad.json"
one "failed check"        0 "select 0 gave 0" cat "$w/bad.json"
one "missing"             0 "there is no backup under nothing/" cat "$w/bad.json"
one "no ping when bad"    1 "" grep "GET /bad/ping" "$w/hooks.log"
one "problems first"      0 "3 of 3 backups do not work" grep /bad/slack "$w/hooks.log"
S3_SECRET=wrong one "wrong secret" 2 "the secret key or the region is wrong" "$bin" run --quiet shop -c "$w/good.toml"
one "docker is down"      2 "Docker does not answer" env DOCKER_HOST=tcp://127.0.0.1:1 "$bin" run --quiet shop -c "$w/good.toml"
one "nothing left behind" 1 "" sh -c "docker ps -aq --filter label=restorecheck | grep . || find /tmp -maxdepth 1 -name 'restorecheck-*' | grep ."
[ "$fails" = 0 ] && echo "all good" || { echo "$fails failed"; exit 1; }
