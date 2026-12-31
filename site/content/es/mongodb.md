title: Cómo probar un backup de MongoDB restaurándolo
description: Restaura un mongodump en un contenedor temporal, cuenta los documentos y confirma que el backup sirve. A mano y luego cada noche.
heading: prueba un backup de mongodb

`mongodump` puede escribir una carpeta o un solo archivo. Ambos se restauran en un servidor vacío.

## a mano

Arranca un servidor con la versión del original y sin red:

```sh
docker run -d --rm --name mongotest --network none mongo:7.0
sleep 5
```

Para un archivo hecho con `mongodump --gzip --archive`:

```sh
docker exec -i mongotest mongorestore --gzip --archive < tienda.archive.gz
```

Para la carpeta que escribe `mongodump`, empacada en un tar:

```sh
docker exec -i mongotest tar -xz -C /tmp < dump.tar.gz
docker exec mongotest mongorestore /tmp/dump
```

Cuenta los documentos y borra el servidor:

```sh
docker exec mongotest mongosh --quiet tienda --eval 'db.pedidos.countDocuments({})'
docker rm -fv mongotest
```

## trampas

- **Lee la última línea, no solo el código de salida.** `mongorestore` dice cuántos documentos restauró y cuántos fallaron.
- **Un backup de Coolify llamado `.tar.gz` no es un tar.** Es un archivo de `mongodump` comprimido y se restaura con `--gzip --archive`.
- **Sin opciones de replica set, un dump no es un solo instante.** Las colecciones se copian una tras otra. Usa `--oplog` si las tuyas dependen entre sí.
- **MongoDB 5 y superiores necesitan una CPU con AVX.** Si el contenedor se detiene de inmediato con código 132, es por eso.

## cada noche

restorecheck hace esto con el backup más reciente de tu bucket. Distingue un archivo de una carpeta, toma la versión y cuenta los documentos de cada colección:

```toml
[[backup]]
name = "eventos"
prefix = "mongo/eventos-"
checks = ["db.pedidos.countDocuments({}) > 1000"]
```
