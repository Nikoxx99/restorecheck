# restorecheck

Cada noche restaura el último backup de tu base de datos en un contenedor temporal y te dice si sirve. PostgreSQL, MySQL, MariaDB y MongoDB, desde S3, Cloudflare R2 o un archivo local.

**[restorecheck.nicodelatam.com](https://restorecheck.nicodelatam.com/es/)** · [documentación](https://restorecheck.nicodelatam.com/es/docs/) · [guía de Coolify](https://restorecheck.nicodelatam.com/es/guias/coolify/) · [in English](README.md)

[![restorecheck](site/public/card-es.png)](https://restorecheck.nicodelatam.com/es/)

## Revisa un archivo

```sh
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$PWD:/backups:ro" \
  ghcr.io/nikoxx99/restorecheck file /backups/tienda.dump
```

Reconoce por su contenido `pg_dump` (custom, tar y SQL), `pg_dumpall`, `mysqldump`, `mariadb-dump` y `mongodump`, comprimidos o no con gzip o zstd, y restaura en la versión de la que salió el dump.

## Revisa cada noche

Guarda [`restorecheck.example.toml`](restorecheck.example.toml) como `restorecheck.toml`, edítalo y usa [`docker-compose.yml`](docker-compose.yml):

```sh
docker compose run --rm restorecheck discover     # escribe un [[backup]] por cada base del bucket
docker compose run --rm restorecheck test-notify  # envía un mensaje de muestra
docker compose run --rm restorecheck run          # revisa todo ahora
docker compose up -d                              # revisa según el horario
```

Todos los ajustes están en la [documentación](https://restorecheck.nicodelatam.com/es/docs/).

## Qué revisa

1. El archivo más nuevo es reciente y no se encogió de golpe.
2. Está completo: se descomprime hasta el final y un dump SQL trae su última línea.
3. Se restaura sin errores en un contenedor sin red.
4. Todas las tablas se pueden leer, y hay al menos las tablas y filas que esperas.
5. Tus propias consultas se cumplen.

La respuesta es **good** (sirve), **bad** (no sirve) o **unchecked** (no se pudo revisar). Una falla de la red, las llaves o la imagen es unchecked, nunca bad. Avisa por Slack, Discord o correo.

restorecheck usa el socket de Docker, y quien controla ese socket controla la máquina: córrelo en un servidor al que le confíes tus datos.

[Licencia MIT](LICENSE).
