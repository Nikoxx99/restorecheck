# restorecheck

Every night it restores your latest database backup in a throwaway container and tells you if it works. PostgreSQL, MySQL, MariaDB and MongoDB, from S3, Cloudflare R2 or a local file.

**[restorecheck.nicodelatam.com](https://restorecheck.nicodelatam.com)** · [documentation](https://restorecheck.nicodelatam.com/docs/) · [Coolify guide](https://restorecheck.nicodelatam.com/guides/coolify/) · [en español](README.es.md)

[![CI](https://github.com/Nikoxx99/restorecheck/actions/workflows/ci.yml/badge.svg)](https://github.com/Nikoxx99/restorecheck/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Nikoxx99/restorecheck?color=dc1f3a)](https://github.com/Nikoxx99/restorecheck/releases)
[![Docker](https://img.shields.io/badge/docker-ghcr.io-dc1f3a)](https://github.com/Nikoxx99/restorecheck/pkgs/container/restorecheck)
[![MIT](https://img.shields.io/badge/license-MIT-0a0a0a)](LICENSE)

[![restorecheck](site/public/card.png)](https://restorecheck.nicodelatam.com)

## Check one file

```sh
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD:/backups:ro" \
  ghcr.io/nikoxx99/restorecheck file /backups/shop.dump
```

```
pg-dump-shop-1767153600.dmp  PostgreSQL  pg-dump-shop-1767153600.dmp
  ok  read      25.2 MB
  ok  restored  into postgres:16 in 2 s
  ok  contents  42 tables, 1,204,331 rows
   GOOD  in 3 s
```

It recognizes `pg_dump` (custom, tar and SQL), `pg_dumpall`, `mysqldump`, `mariadb-dump` and `mongodump` by their content, plain or compressed with gzip or zstd, and restores into the version the dump came from.

## Check every night

Save [`restorecheck.example.toml`](restorecheck.example.toml) as `restorecheck.toml` and edit it:

```toml
schedule = "0 4 * * *"
timezone = "America/New_York"

[storage]
endpoint = "https://ACCOUNT.r2.cloudflarestorage.com"
bucket = "backups"
access_key = "$S3_ACCESS_KEY"
secret_key = "$S3_SECRET_KEY"

[notify]
slack = "$SLACK_WEBHOOK"

[[backup]]
name = "shop"
prefix = "postgres/shop-"
checks = ["select count(*) > 0 from orders"]
```

Start it with [`docker-compose.yml`](docker-compose.yml):

```sh
docker compose run --rm restorecheck discover     # writes a [[backup]] for each database in the bucket
docker compose run --rm restorecheck test-notify  # sends a sample message
docker compose run --rm restorecheck run          # checks everything now
docker compose up -d                              # checks on schedule
```

Every setting is in the [documentation](https://restorecheck.nicodelatam.com/docs/).

## What it checks

1. The newest file under the prefix is recent and did not shrink suddenly.
2. It is complete: it unpacks to the end, and a SQL dump has its last line.
3. It restores without errors into a container with no network.
4. Every table can be read, and there are at least as many tables and rows as you expect.
5. Your own queries hold.

The answer is **good**, **bad** or **unchecked**. A failure of the network, the credentials or the image is unchecked, never bad. Results go to Slack, Discord or email, and a ping to a service such as Healthchecks covers the night restorecheck itself is down.

## Security

restorecheck starts containers through the Docker socket, and whoever controls that socket controls the machine. Run it on a server you trust with your data. A storage key that can only list and read is enough. The downloaded file and the container are deleted at the end, and the container stops itself if restorecheck dies halfway. Report vulnerabilities [privately](SECURITY.md).

## Build

The tool, the website, its worker and its artwork are written in [Blood](https://blood-lang.org) 0.0.28. The binary is static, about 1.3 MB, and drives `docker` and `curl`.

```sh
bash scripts/blood.sh test cli
bash scripts/blood.sh build restorecheck.main --release --target x86_64-unknown-linux-musl -o target/restorecheck
test/e2e.sh target/restorecheck   # real databases, a signing S3 server and a mail server, in Docker
```

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to send a change.

## License

[MIT](LICENSE). `vendor/blood-web` is © Anomaly, [MIT](vendor/blood-web/LICENSE). [OpenMono](site/public/fonts/OpenMono-OFL.txt) and [Anton](site/public/fonts/Anton-OFL.txt) are under the SIL Open Font License 1.1.
