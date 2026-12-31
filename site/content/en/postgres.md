title: How to test a PostgreSQL backup by restoring it
description: Restore a pg_dump or pg_dumpall file into a throwaway container, read every table and find out if the backup works. By hand, then every night.
heading: test a postgresql backup

A dump can finish without errors and still be useless: the disk filled up, the connection dropped halfway, or the file on S3 is an error message. Restoring it is the only proof.

## by hand

Start an empty server with the same major version as the original. It has no network, so nothing in the dump can reach the outside:

```sh
docker run -d --rm --name pgtest --network none \
  -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16
sleep 5
docker exec pgtest createdb -U postgres -T template0 restored
```

Restore the file. For the custom format (`pg_dump -Fc`, the one Coolify uses):

```sh
docker exec -i pgtest pg_restore -U postgres -d restored \
  --no-owner --no-acl < shop.dump
```

For plain SQL:

```sh
gunzip -c shop.sql.gz | docker exec -i pgtest psql -q -U postgres -d restored
```

Then ask it something only good data can answer, and delete it:

```sh
docker exec pgtest psql -U postgres -d restored -c "select max(created_at) from orders"
docker rm -fv pgtest
```

## traps

- **A cut SQL dump restores without errors.** If the file ends in the middle of a `COPY`, `psql` takes the end of the file as the end of the data. Look at the last lines: a complete dump ends with `-- PostgreSQL database dump complete`.
- **`psql` exits with 0 after SQL errors**, unless you pass `-v ON_ERROR_STOP=1`.
- **`role "app" does not exist` is harmless.** Roles are not part of `pg_dump`. Use `--no-owner --no-acl`, or back them up with `pg_dumpall --roles-only`.
- **`unsupported version in file header`** means the dump comes from a newer `pg_dump`. Restore it with that version or a newer one.
- **`extension "vector" is not available`** is a problem of the image. Use `pgvector/pgvector:pg16`, `postgis/postgis:16-3.5` or your own.

## every night

restorecheck does all of the above with the newest backup in your bucket. It picks the version from the dump, tells harmless errors from real ones and counts the rows of every table:

```toml
[[backup]]
name = "shop"
prefix = "postgres/shop-"
checks = [
  "select count(*) > 1000 from customers",
  "select max(created_at) > now() - interval '2 days' from orders",
]
```
