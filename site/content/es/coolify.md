title: Backups de Coolify: comprueba que se restauran
description: Coolify guarda tus bases de datos en S3 o R2. Despliega restorecheck a su lado para restaurar el último backup cada noche y saber si sirve.
heading: revisa tus backups de coolify

Coolify te dice que un backup se creó y se subió. restorecheck te dice que se puede restaurar. Funciona con los backups programados de PostgreSQL, MySQL, MariaDB y MongoDB que envías a S3 o Cloudflare R2.

## despliégalo

1. En el proveedor de tu bucket, crea una llave que solo pueda leer ese bucket.
2. En Coolify, agrega un recurso **Docker Compose Empty** y pega esto:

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

3. En **Environment Variables**, llena las llaves. `RESTORECHECK_CONFIG` lleva la configuración; márcala como multiline y literal:

```toml
schedule = "0 5 * * *"
timezone = "America/Bogota"

[storage]
endpoint = "https://CUENTA.r2.cloudflarestorage.com"
bucket = "coolify-backups"
access_key = "$S3_ACCESS_KEY"
secret_key = "$S3_SECRET_KEY"

[notify]
discord = "$DISCORD_WEBHOOK"

[[backup]]
name = "tienda"
prefix = "data/coolify/backups/databases/mi-equipo-0/tienda-abc123/pg-dump-tienda-"
```

Prográmalo al menos una hora después de tus backups.

## encuentra las rutas

Coolify guarda cada base de datos en una ruta con su equipo y su identificador. Abre la terminal del recurso y deja que restorecheck las escriba:

```sh
restorecheck discover
```

Imprime un `[[backup]]` por cada base de datos del bucket. Copia los que quieras a la configuración, vuelve a desplegar y pruébalos:

```sh
restorecheck run
```

## bueno saberlo

- Coolify nombra `.dmp` los dumps en formato custom y `.tar.gz` los archivos de MongoDB. restorecheck mira el contenido, no el nombre.
- La opción de respaldar todas las bases produce un solo `.gz` con todo adentro. También funciona; agrega `database = "tienda"` si usas `checks`.
- Si tus bases son grandes, córrelo en un servidor distinto al de producción: restaurar consume CPU y disco.
