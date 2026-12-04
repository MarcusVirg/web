# Personal Site

## Website Infrastructure

The website itself is a static site running little Javascript.

Cloudflare Workers serves the generated Astro assets and the comment API. The
comment system uses Cloudflare D1 for storage and the Workers Rate Limiting API
for rate limiting. Terraform owns
the durable Cloudflare resources; see [`../../infra/README.md`](../../infra/README.md)
for authentication, initialization, deployment, and DNS cutover instructions.

## Local quality checks

Run the following from the monorepo root:

```sh
npm ci
npm run personal-web:cloudflare:types
npm run personal-web:check
npm run personal-web:build
npm run personal-web:cloudflare:dry-run
```

The combined check runs Astro type checking, Oxlint, and Oxfmt in check mode.
To fix lint issues or apply formatting, use `npm run personal-web:lint:fix` or
`npm run personal-web:format`. The checks cover personal website source and
configuration, including Astro and Svelte files. Generated Worker types,
build output, and authored Markdown posts are excluded from formatting.
The archive workspace is not included in these checks.

## GitHub Actions

The `Personal website` workflow checks and builds every pull request targeting
`main` and every push to `main`. Trusted pull requests from this repository
upload a Worker version with a stable `pr-<number>` preview alias and update
a PR comment with the URL. Fork pull requests run the quality checks only.
Preview uploads and automatic production deployments run only if the event
changes a file under `sites/personal-web/`. Quality checks still run for every
event so the required status check is always reported. A manual workflow
dispatch on `main` explicitly requests a production redeployment.

The quality job selects the latest stable Node.js version available through
`actions/setup-node`; deployment jobs reuse the version it resolved.

Preview versions share the production D1 database, rate limiter, and Worker
secret. Only trusted code should receive preview deployment credentials.
Preview jobs never apply D1 migrations or activate a version for production.
Smoke tests use read-only requests. Production smoke tests run as a separate
job after deployment, so they cannot obscure whether the deployment succeeded.
They report HTTP status codes and Cloudflare Ray IDs and challenge headers.
Bot challenges remain visible as failures; they are not bypassed.

Configure the following in GitHub **Settings → Environments** before enabling
deployments:

| Environment  | Variable                | Secret                 |
| ------------ | ----------------------- | ---------------------- |
| `preview`    | `CLOUDFLARE_ACCOUNT_ID` | `CLOUDFLARE_API_TOKEN` |
| `production` | `CLOUDFLARE_ACCOUNT_ID` | `CLOUDFLARE_API_TOKEN` |

Use separate minimally scoped account tokens: Workers Scripts Edit for
preview and Workers Scripts Edit plus D1 Edit for production. Include any
account read permissions Wrangler requires. Neither token needs R2 or zone
administration permissions. Because previews share the Worker, the preview
token is still privileged; restrict preview deployments to trusted contributors.
Restrict the production environment's deployment branches to `main` and
require the **Quality checks and build** status check before merging.

Production runs apply outstanding D1 migrations before deploying the checked
build. Keep migrations compatible with the currently deployed Worker until
the new version is active. Terraform remains a separate reviewed process.
