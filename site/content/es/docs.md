title: Instala y configura restorecheck
description: Corre restorecheck sobre un archivo o cada noche en un servidor. Todos los ajustes de almacenamiento, revisiones, horario y avisos.
heading: instala y configura

## revisa un archivo

Necesitas Docker. Dale cualquier backup y te dice si se puede restaurar:

```sh
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD:/backups:ro" \
  ghcr.io/nikoxx99/restorecheck file /backups/tienda.dump
```

Reconoce el formato por el contenido, así que el nombre no importa. Acepta `pg_dump` en formato custom, tar o SQL, `pg_dumpall`, `mysqldump`, `mariadb-dump` y `mongodump` como archivo único o como un tar de su carpeta. Todos pueden venir comprimidos con gzip o zstd.

También hay un [binario único para Linux](https://github.com/Nikoxx99/restorecheck/releases) en x86-64 y arm64. Necesita `docker` y `curl` 8 o superior.

## revisa cada noche

Guarda esto como `restorecheck.toml`:

```toml
schedule = "0 4 * * *"
timezone = "America/Bogota"

[storage]
endpoint = "https://CUENTA.r2.cloudflarestorage.com"
bucket = "backups"
access_key = "$S3_ACCESS_KEY"
secret_key = "$S3_SECRET_KEY"

[notify]
slack = "$SLACK_WEBHOOK"

[[backup]]
name = "tienda"
prefix = "postgres/tienda-"
checks = ["select count(*) > 0 from pedidos"]
```

Un valor como `"$S3_ACCESS_KEY"` se lee de las variables de entorno. Arráncalo con este `docker-compose.yml`:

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

Pruébalo sin esperar a la noche:

```sh
docker compose run --rm restorecheck discover     # escribe un [[backup]] por cada base de datos del bucket
docker compose run --rm restorecheck test-notify  # envía un mensaje de muestra
docker compose run --rm restorecheck run          # revisa todo ahora
```

Si no puedes montar un archivo, pon la configuración completa en la variable `RESTORECHECK_CONFIG`.

## almacenamiento

| ajuste | por defecto | |
|---|---|---|
| `endpoint` | Amazon S3 | la dirección de R2, MinIO, B2 o cualquier servicio compatible con S3 |
| `region` | `auto` | obligatoria en Amazon S3 |
| `bucket` | | |
| `access_key`, `secret_key` | | basta una llave que solo pueda listar y leer |
| `session_token` | | para credenciales temporales |

## cada backup

| ajuste | por defecto | |
|---|---|---|
| `name` | | como aparece en los mensajes |
| `prefix` | | el comienzo de la ruta en el bucket; se revisa el más reciente |
| `max_age_hours` | `26` | más viejo que esto es malo; `0` lo apaga |
| `max_shrink` | `50` | malo si perdió más de este porcentaje frente al anterior; `100` lo apaga |
| `min_tables`, `min_rows` | `1` | lo mínimo que debe traer |
| `checks` | | consultas que no pueden responder vacío, cero, falso o nulo |
| `database` | | la base que leen las consultas, cuando el backup trae varias |
| `image` | la versión del dump | la imagen donde se restaura, para extensiones como TimescaleDB |
| `memory` | sin límite | por ejemplo `2g` |
| `timeout_minutes` | `60` | el límite de cada paso |

En MongoDB una consulta es una expresión de `mongosh`, como `db.pedidos.countDocuments({})`.

## avisos

```toml
[notify]
when = "problems"                      # o "always", que es lo normal
slack = "$SLACK_WEBHOOK"
discord = "$DISCORD_WEBHOOK"
ping = "https://hc-ping.com/tu-id"     # se abre solo cuando todos los backups sirven

[notify.email]
to = "tu@example.com, equipo@example.com"
from = "restorecheck <backups@example.com>"
server = "smtps://smtp.example.com:465"
user = "$SMTP_USER"
password = "$SMTP_PASSWORD"
```

`ping` cubre el caso en que restorecheck mismo se caiga: un servicio como Healthchecks te avisa cuando deja de llegar. Los mensajes llegan en inglés.

## qué significa el resultado

| resultado | código de salida | |
|---|---|---|
| good | 0 | se restauró y todas las consultas se cumplen |
| bad | 1 | falta, está viejo, dañado o no trae lo esperado |
| unchecked | 2 | falló otra cosa: red, credenciales, disco, Docker o la imagen |

`--json` entrega el mismo resultado para tus scripts.

## antes de montar el socket de Docker

restorecheck crea contenedores, así que necesita el socket de Docker, y quien controla ese socket controla la máquina. Córrelo en un servidor al que le confíes tus datos. Los contenedores que crea no tienen red y se borran al final, junto con el archivo descargado.

Necesita disco libre para unas cuatro veces el tamaño del backup más 1 GB. Si hay menos, se detiene antes de descargar.
