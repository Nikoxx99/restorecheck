title: How to test a MySQL or MariaDB backup by restoring it
description: Restore a mysqldump or mariadb-dump file into a throwaway container and find out if it works. The commands, the traps and how to automate it.
heading: test a mysql backup

`mysqldump` writes plain text, so a damaged file looks like a good one until someone needs it.

## by hand

Check the end of the file first. A complete dump closes with a line that starts with `-- Dump completed`:

```sh
tail -n 1 shop.sql              # or: gunzip -c shop.sql.gz | tail -n 1
```

Start an empty server of the same version, with no network:

```sh
docker run -d --rm --name mytest --network none \
  -e MYSQL_ALLOW_EMPTY_PASSWORD=1 -e MYSQL_DATABASE=restored mysql:8.4
until docker exec mytest mysqladmin ping -h127.0.0.1 --silent; do sleep 1; done
```

Restore, ask and delete:

```sh
docker exec -i mytest mysql -uroot restored < shop.sql
docker exec mytest mysql -uroot restored -e "select max(created_at) from orders"
docker rm -fv mytest
```

For MariaDB use the image `mariadb:11.4`, the variable `MARIADB_ALLOW_EMPTY_ROOT_PASSWORD` and the programs `mariadb` and `mariadb-admin`.

## traps

- **`Access denied` right after restoring `--all-databases`.** The dump also brings the users of the original server, and the root password becomes the old one.
- **`Unknown collation: 'utf8mb4_0900_ai_ci'`** appears when a MySQL 8 dump goes into MariaDB or an older MySQL. Restore into the same engine and version.
- **The first line of recent MariaDB dumps** is a comment about sandbox mode that the MySQL client may reject. Restore them with the `mariadb` client.
- **The backup of an empty database is a valid file.** Count rows, not only errors.

## every night

restorecheck does this with the newest backup in your bucket. It recognises MySQL and MariaDB, picks the version from the dump and counts the rows of every table:

```toml
[[backup]]
name = "shop"
prefix = "mysql/shop-"
checks = ["select max(created_at) > now() - interval 2 day from orders"]
```
