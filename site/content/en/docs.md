title: Install and configure restorecheck
description: Run restorecheck once on a file or every night on a server. Every setting for storage, checks, schedule and alerts, with examples.
heading: install and configure

## check one file

You need Docker. Point the command at any backup and it tells you whether it restores:

```sh
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD:/backups:ro" \
  ghcr.io/nikoxx99/restorecheck file /backups/shop.dump
```

It reads the format from the content, so the name does not matter. It accepts `pg_dump` in custom, tar or SQL format, `pg_dumpall`, `mysqldump`, `mariadb-dump`, and `mongodump` as an archive or as a tar of its folder. Any of them can be compressed with gzip or zstd.

There is also a [single binary for Linux](https://github.com/Nikoxx99/restorecheck/releases) on x86-64 and arm64. It needs `docker` and `curl` 8 or newer.

## check every night

Save this as `restorecheck.toml`:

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

A value like `"$S3_ACCESS_KEY"` is read from the environment. Start it with this `docker-compose.yml`:

```yaml
services:
  restorecheck:
    image: ghcr.io/nikoxx99/restorecheck
    restart: unless-stopped
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - ./restorecheck.toml:/restorecheck.toml:ro
    environment:
      S3_ACCESS_KEY: ${S3_ACCESS_KEY}
      S3_SECRET_KEY: ${S3_SECRET_KEY}
      SLACK_WEBHOOK: ${SLACK_WEBHOOK}
```

Then try it without waiting for the night:

```sh
docker compose run --rm restorecheck discover     # writes a [[backup]] for each database in the bucket
docker compose run --rm restorecheck test-notify  # sends a sample message
docker compose run --rm restorecheck run          # checks everything now
```

If you cannot mount a file, put the whole configuration in the `RESTORECHECK_CONFIG` variable.

## storage

| setting | default | |
|---|---|---|
| `endpoint` | Amazon S3 | the address of R2, MinIO, B2 or any S3-compatible service |
| `region` | `auto` | required on Amazon S3 |
| `bucket` | | |
| `access_key`, `secret_key` | | a key that can only list and read is enough |
| `session_token` | | for temporary credentials |

## each backup

| setting | default | |
|---|---|---|
| `name` | | how it appears in messages |
| `prefix` | | the start of the object key; the newest one under it is checked |
| `max_age_hours` | `26` | older than this is bad; `0` turns it off |
| `max_shrink` | `50` | bad if it lost more than this percentage since the previous backup; `100` turns it off |
| `min_tables`, `min_rows` | `1` | the least it must hold |
| `checks` | | queries that must not answer empty, zero, false or null |
| `database` | | which database the checks read, when the backup holds several |
| `image` | the version of the dump | the image to restore into, for extensions such as TimescaleDB |
| `memory` | no limit | for example `2g` |
| `timeout_minutes` | `60` | the limit for each step |

For MongoDB a check is a `mongosh` expression, such as `db.orders.countDocuments({})`.

## alerts

```toml
[notify]
when = "problems"                      # or "always", the default
slack = "$SLACK_WEBHOOK"
discord = "$DISCORD_WEBHOOK"
ping = "https://hc-ping.com/your-id"   # opened only when every backup is good

[notify.email]
to = "you@example.com, team@example.com"
from = "restorecheck <backups@example.com>"
server = "smtps://smtp.example.com:465"
user = "$SMTP_USER"
password = "$SMTP_PASSWORD"
```

`ping` covers the case where restorecheck itself is down: a service such as Healthchecks warns you when the ping stops arriving.

## what the result means

| result | exit status | |
|---|---|---|
| good | 0 | it restored and every check holds |
| bad | 1 | it is missing, old, damaged or not what you expected |
| unchecked | 2 | something else failed: network, credentials, disk, Docker or the image |

`--json` prints the same result for scripts.

## before you mount the Docker socket

restorecheck starts containers, so it needs the Docker socket, and whoever controls that socket controls the machine. Run it on a server you trust with your data. The containers it starts have no network and are deleted at the end, along with the downloaded file.

It needs free disk for about four times the size of the backup plus 1 GB, and stops before downloading if there is less.
