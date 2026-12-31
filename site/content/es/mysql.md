title: Cómo probar un backup de MySQL o MariaDB
description: Restaura un mysqldump o mariadb-dump en un contenedor temporal y confirma que sirve. Los comandos, las trampas y cómo automatizarlo.
heading: prueba un backup de mysql

`mysqldump` escribe texto plano, así que un archivo dañado se ve igual a uno bueno hasta que alguien lo necesita.

## a mano

Mira primero el final del archivo. Un dump completo cierra con una línea que empieza por `-- Dump completed`:

```sh
tail -n 1 tienda.sql              # o: gunzip -c tienda.sql.gz | tail -n 1
```

Arranca un servidor vacío de la misma versión y sin red:

```sh
docker run -d --rm --name mytest --network none \
  -e MYSQL_ALLOW_EMPTY_PASSWORD=1 -e MYSQL_DATABASE=restored mysql:8.4
until docker exec mytest mysqladmin ping -h127.0.0.1 --silent; do sleep 1; done
```

Restaura, pregunta y borra:

```sh
docker exec -i mytest mysql -uroot restored < tienda.sql
docker exec mytest mysql -uroot restored -e "select max(creado) from pedidos"
docker rm -fv mytest
```

En MariaDB usa la imagen `mariadb:11.4`, la variable `MARIADB_ALLOW_EMPTY_ROOT_PASSWORD` y los programas `mariadb` y `mariadb-admin`.

## trampas

- **`Access denied` justo después de restaurar `--all-databases`.** El dump también trae los usuarios del servidor original, y la clave de root pasa a ser la antigua.
- **`Unknown collation: 'utf8mb4_0900_ai_ci'`** aparece cuando un dump de MySQL 8 se restaura en MariaDB o en un MySQL más viejo. Usa el mismo motor y la misma versión.
- **La primera línea de los dumps recientes de MariaDB** es un comentario sobre el modo sandbox que el cliente de MySQL puede rechazar. Restáuralos con el cliente `mariadb`.
- **El backup de una base vacía es un archivo válido.** Cuenta filas, no solo errores.

## cada noche

restorecheck hace esto con el backup más reciente de tu bucket. Distingue MySQL de MariaDB, toma la versión del dump y cuenta las filas de cada tabla:

```toml
[[backup]]
name = "tienda"
prefix = "mysql/tienda-"
checks = ["select max(creado) > now() - interval 2 day from pedidos"]
```
