title: Coolify backups: check that they restore, every night
description: Coolify saves your databases to S3 or R2. Deploy restorecheck next to them to restore the latest backup every night and hear if it works.
heading: check your coolify backups

Coolify tells you that a backup was created and uploaded. restorecheck tells you that it can be restored. It works with the scheduled backups of PostgreSQL, MySQL, MariaDB and MongoDB that you send to S3 or Cloudflare R2.

## deploy it

1. In your bucket's provider, create a key that can only read that bucket.
2. In Coolify, add a **Docker Compose Empty** resource and paste this:

```yaml
services:
  restorecheck:
    image: ghcr.io/nikoxx99/restorecheck
    restart: unless-stopped
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
    environment:
      S3_ACCESS_KEY: ${S3_ACCESS_KEY}
      S3_SECRET_KEY: ${S3_SECRET_KEY}
      DISCORD_WEBHOOK: ${DISCORD_WEBHOOK}
      RESTORECHECK_CONFIG: ${RESTORECHECK_CONFIG}
```

3. Under **Environment Variables**, fill in the keys. `RESTORECHECK_CONFIG` holds the configuration; mark it as multiline and literal:

```toml
schedule = "0 5 * * *"
timezone = "America/New_York"

[storage]
endpoint = "https://ACCOUNT.r2.cloudflarestorage.com"
bucket = "coolify-backups"
access_key = "$S3_ACCESS_KEY"
secret_key = "$S3_SECRET_KEY"

[notify]
discord = "$DISCORD_WEBHOOK"

[[backup]]
name = "shop"
prefix = "data/coolify/backups/databases/my-team-0/shop-abc123/pg-dump-shop-"
```

Schedule it at least an hour after your backups.

## find the prefixes

Coolify stores each database under a path with its team and its identifier. Open the terminal of the resource and let restorecheck write them:

```sh
restorecheck discover
```

It prints one `[[backup]]` for each database in the bucket. Copy the ones you want into the configuration, redeploy and try them:

```sh
restorecheck run
```

## good to know

- Coolify names custom-format dumps `.dmp` and MongoDB archives `.tar.gz`. restorecheck looks at the content, not the name.
- The option to back up all databases produces one `.gz` file with everything in it. It works too; add `database = "shop"` if you use `checks`.
- If your databases are large, run it on a different server than production: restoring uses CPU and disk.
