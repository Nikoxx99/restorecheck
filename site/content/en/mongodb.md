title: How to test a MongoDB backup by restoring it
description: Restore a mongodump archive into a throwaway container, count the documents and find out if the backup works. By hand, then every night.
heading: test a mongodb backup

`mongodump` can write a folder or a single archive. Both restore the same way into an empty server.

## by hand

Start a server with the version of the original and no network:

```sh
docker run -d --rm --name mongotest --network none mongo:7.0
sleep 5
```

For an archive made with `mongodump --gzip --archive`:

```sh
docker exec -i mongotest mongorestore --gzip --archive < shop.archive.gz
```

For the folder that `mongodump` writes, packed as a tar:

```sh
docker exec -i mongotest tar -xz -C /tmp < dump.tar.gz
docker exec mongotest mongorestore /tmp/dump
```

Count the documents and delete the server:

```sh
docker exec mongotest mongosh --quiet shop --eval 'db.orders.countDocuments({})'
docker rm -fv mongotest
```

## traps

- **Read the last line, not only the exit status.** `mongorestore` reports how many documents were restored and how many failed.
- **A Coolify backup named `.tar.gz` is not a tar.** It is a compressed `mongodump` archive, so it is restored with `--gzip --archive`.
- **Without replica set options, a dump is not one instant.** Collections are copied one after another. Use `--oplog` if yours depend on each other.
- **MongoDB 5 and newer need a CPU with AVX.** If the container stops at once with code 132, that is why.

## every night

restorecheck does this with the newest backup in your bucket. It tells an archive from a folder, picks the version and counts the documents of every collection:

```toml
[[backup]]
name = "events"
prefix = "mongo/events-"
checks = ["db.orders.countDocuments({}) > 1000"]
```
