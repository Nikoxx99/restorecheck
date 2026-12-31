title: Cómo probar un backup de PostgreSQL restaurándolo
description: Restaura un pg_dump o pg_dumpall en un contenedor temporal, lee todas las tablas y confirma que el backup sirve. A mano y luego cada noche.
heading: prueba un backup de postgresql

Un dump puede terminar sin errores y no servir para nada: se llenó el disco, se cayó la conexión a la mitad o el archivo en S3 es un mensaje de error. La única prueba es restaurarlo.

## a mano

Arranca un servidor vacío con la misma versión mayor del original. No tiene red, así que nada del dump puede salir:

```sh
docker run -d --rm --name pgtest --network none \
  -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16
sleep 5
docker exec pgtest createdb -U postgres -T template0 restored
```

Restaura el archivo. Para el formato custom (`pg_dump -Fc`, el que usa Coolify):

```sh
docker exec -i pgtest pg_restore -U postgres -d restored \
  --no-owner --no-acl < tienda.dump
```

Para SQL plano:

```sh
gunzip -c tienda.sql.gz | docker exec -i pgtest psql -q -U postgres -d restored
```

Pregúntale algo que solo respondan datos buenos y bórralo:

```sh
docker exec pgtest psql -U postgres -d restored -c "select max(creado) from pedidos"
docker rm -fv pgtest
```

## trampas

- **Un SQL cortado se restaura sin errores.** Si el archivo termina en medio de un `COPY`, `psql` toma el final del archivo como el final de los datos. Mira las últimas líneas: un dump completo termina con `-- PostgreSQL database dump complete`.
- **`psql` sale con 0 aunque haya errores de SQL**, a menos que uses `-v ON_ERROR_STOP=1`.
- **`role "app" does not exist` es inofensivo.** Los roles no vienen en `pg_dump`. Usa `--no-owner --no-acl` o guárdalos con `pg_dumpall --roles-only`.
- **`unsupported version in file header`** quiere decir que el dump viene de un `pg_dump` más nuevo. Restáuralo con esa versión o una superior.
- **`extension "vector" is not available`** es un problema de la imagen. Usa `pgvector/pgvector:pg16`, `postgis/postgis:16-3.5` o la tuya.

## cada noche

restorecheck hace todo lo anterior con el backup más reciente de tu bucket. Toma la versión del dump, distingue los errores inofensivos de los reales y cuenta las filas de cada tabla:

```toml
[[backup]]
name = "tienda"
prefix = "postgres/tienda-"
checks = [
  "select count(*) > 1000 from clientes",
  "select max(creado) > now() - interval '2 days' from pedidos",
]
```
