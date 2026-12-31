# restorecheck

Restores the newest database backup from S3 or R2 in a throwaway container and says whether it works. It is for people who run their own databases, many of them with Coolify, and never tried a restore. Tool, website, worker and artwork are written in Blood 0.0.28.

## Pieces

- `cli/`: `config` (TOML), `storage` (lists and downloads), `sniff` (format and version from the content), `restore` (containers, and `judge`, which tells a broken dump from a harmless error), `run` (the steps of a check), `report`, `notify`, `main` (commands and schedule).
- `site/`: static generator, styles and `content/{en,es}` guides. `edge/`: Cloudflare worker with the security headers. `art/`: `disk.png` is drawn by `rc_art`; `card.html` and `icon.html` are photographed with `shot.mjs`.
- `vendor/blood-web`: the web framework. Do not edit it here.

## Commands

- `bash scripts/blood.sh check|lint|test cli`. On Windows it runs in WSL over a copy.
- `bash scripts/blood.sh build restorecheck.main --release --target x86_64-unknown-linux-musl -o target/restorecheck`, then `test/e2e.sh target/restorecheck` in Linux with Docker.
- `bash scripts/build.sh` writes the website to `dist/`; `node scripts/serve.mjs` serves it. `pnpm run deploy` publishes it, after merging to `main`, and `pnpm indexnow` tells the search engines.
- A release is a tag `vX.Y.Z` that matches `VERSION` in `cli/main.blood` and `cli/package.blood`: it publishes the image and the binaries.

## Rules

- Three verdicts. `Broken` means the backup is bad; `Blocked` means it could not be checked (network, keys, disk, Docker, image, missing program). When in doubt it is `Blocked`: a false alarm teaches people to ignore the message, and a false "good" is worse. An unknown restore error is never good.
- Every change in what counts as good or bad gets a case in `test/e2e.sh` with a dump made by the real tool.
- Backups are hostile input. The container has no network, no mounts and no privileges, and a limit after which it stops itself. Names that come from the bucket or the dump are quoted before they reach a shell, SQL or a message.
- Secrets reach `curl` through stdin, never through arguments, and never appear in the output.
- The downloaded file and the container are deleted on every path, and `sweep` removes what a kill left behind.
- `curl` does TLS, S3 signatures and SMTP, and the `docker` command does the containers. Do not add a library for that.
- Unknown settings are an error with a hint, so a typo never turns a check off.
- The tool speaks English. The website is in English (`/`) and Spanish (`/es/`), with the same pages; the output shown there is copied from real runs.
- Style of the Blood website: `#0a0a0a`, red `#dc1f3a`, lowercase OpenMono, condensed uppercase titles, Anton only for the name, ink stamps for what matters, flat plates without rounded corners.
