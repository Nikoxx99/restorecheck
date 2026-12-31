# Contributing

A wrong answer is the most serious bug here: a broken backup reported as good, or a good one reported as bad. If you find one, include the command that made the dump and the versions of the database and of its client. Never attach real data. Report vulnerabilities [privately](SECURITY.md).

## Run it locally

You need [Blood](https://blood-lang.org) 0.0.28, `clang`, `lld`, `musl-dev` and Docker. On Windows the compiler runs inside WSL.

```sh
bash scripts/blood.sh check cli
bash scripts/blood.sh test cli
bash scripts/blood.sh build restorecheck.main --release --target x86_64-unknown-linux-musl -o target/restorecheck
test/e2e.sh target/restorecheck
```

For the website, with Node.js 24 and pnpm:

```sh
bash scripts/build.sh && node scripts/serve.mjs
```

## Send a change

Branch from `main`, keep each pull request to one change and add a case to `test/e2e.sh` or `cli/restorecheck_tests.blood` that fails without it. Website text goes in English and Spanish.
