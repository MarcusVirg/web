# Cloudflare infrastructure

Terraform owns the Cloudflare zone, DNS records, state backup policies, Worker
container, D1 database, and custom domains. The existing R2 bucket `infra` is
managed independently; Terraform must never create or delete its own state
bucket. Wrangler owns Worker code, assets, bindings, secrets, versions, and
deployments. Do not manage a resource in both tools.

Install Terraform 1.14.x, Node.js/npm, the AWS CLI, and OpenSSL before starting.

## 1. Authenticate

Find the Cloudflare account ID in **Account home > Account details**, then export
it for the Cloudflare tooling:

```sh
export CLOUDFLARE_ACCOUNT_ID="your-32-character-account-id"
```

Terraform uses a custom Cloudflare API token. Create one under **My Profile >
API Tokens > Create Custom Token**. During bootstrap, scope it to the intended
account and grant only:

- Account: Workers Scripts Edit, D1 Edit, and Workers R2 Storage Edit.
- Zone: Zone Edit, DNS Edit, Zone Settings Edit, and Workers Routes Edit.

Zone creation requires the Zone permissions to cover all zones in the selected
account. After `marcusv.me` exists in Cloudflare, replace the bootstrap token
with narrower common/personal-web tokens scoped to that zone. Load a token without
committing it:

```sh
read -r -s CLOUDFLARE_API_TOKEN
export CLOUDFLARE_API_TOKEN
```

Wrangler can use that environment variable too. For day-to-day Wrangler use,
an encrypted OAuth profile is more convenient:

```sh
npm exec --workspace sites/personal-web -- wrangler auth create personal
npm exec --workspace sites/personal-web -- wrangler auth activate personal "$PWD/sites/personal-web"
```

`CLOUDFLARE_API_TOKEN` takes precedence over the activated Wrangler profile.

## 2. Initialize remote state and common infrastructure

Both stacks use the existing Cloudflare R2 bucket `infra` from the start:

| Stack | State key | Lock key |
| --- | --- | --- |
| common | `states/common.tfstate` | `states/common.tfstate.tflock` |
| personal-web | `states/personal-web.tfstate` | `states/personal-web.tfstate.tflock` |

In **R2 > Manage API Tokens**, create an **Object Read & Write** token scoped
only to `infra`. This token is for the S3-compatible state backend and is
separate from `CLOUDFLARE_API_TOKEN`:

```sh
export R2_KEY_ID="your-r2-access-key-id"
read -r -s R2_KEY_SECRET
export R2_KEY_SECRET
```

If these four variables are already injected by your environment, skip the
manual export steps. Source the helper in each shell before running Terraform
against remote state. It maps the public variable names to Terraform and the
S3-compatible backend without writing any credentials to disk:

```sh
source infra/scripts/env.sh
```

Create the ignored backend configurations with the actual account ID:

```sh
for stack in common personal-web; do
  sed "s/REPLACE_WITH_ACCOUNT_ID/${CLOUDFLARE_ACCOUNT_ID}/g" \
    "infra/$stack/backend.hcl.example" >"infra/$stack/backend.hcl"
done
```

For new stacks with no existing local state, initialize against R2 directly:

```sh
terraform -chdir=infra/common init -backend-config=backend.hcl
terraform -chdir=infra/common fmt -check
terraform -chdir=infra/common validate
```

If a stack already has local state or state in another backend, back it up and
inspect the target R2 key before migrating. Use `terraform init -migrate-state
-backend-config=backend.hcl` in that stack rather than starting from empty
state. Never overwrite an existing destination state blindly. Verify migrated
state with `terraform state pull` before removing any local backups.

The common stack reads the existing bucket rather than controlling whether the
bucket itself exists. If an earlier common state managed the bucket itself, the `removed`
block relinquishes that resource without deleting it. The separate backup
retention and lifecycle policy resources still manage their respective bucket
configurations. Inspect current R2 rules before applying and reconcile all
existing rules in configuration so they are not overwritten. Provider 5.22.0
does not support importing either R2 policy resource; the initial plan will
show these policy configurations as creates even when rules already exist.
The configured lifecycle policy preserves the existing default seven-day
multipart upload abort rule.

If the zone is already in Cloudflare, import its zone ID before planning instead
of trying to create it:

```sh
terraform -chdir=infra/common import cloudflare_zone.primary "your-zone-id"
```

Import any other existing managed resources before planning. Review the saved
plan; it must not create, replace, or delete the `infra` bucket:

```sh
terraform -chdir=infra/common plan -out=.terraform/common.tfplan
terraform show infra/common/.terraform/common.tfplan
```

For an entirely new stack with no remote state (and no imported resources), the
first apply can use the saved plan directly. If state already exists, use the
backup wrapper instead.

```sh
# New stack only:
terraform -chdir=infra/common apply .terraform/common.tfplan
# Existing state (including imported resources):
./infra/scripts/apply.sh common infra/common/.terraform/common.tfplan
```

Verify that state is stored remotely:

```sh
terraform -chdir=infra/common state pull
terraform -chdir=infra/common output name_servers
```

## 3. Initialize personal-web

Initialize the personal-web stack using its generated backend configuration (or migrate
its previous state as described above):

```sh
terraform -chdir=infra/personal-web init -backend-config=backend.hcl
terraform -chdir=infra/personal-web fmt -check
terraform -chdir=infra/personal-web validate
```

Custom domains require both an active zone and an already-deployed Worker. The
first personal-web apply therefore creates only the Worker container and D1:

```sh
terraform -chdir=infra/personal-web plan \
  -var='custom_domains_enabled=false' \
  -out=.terraform/personal-web-bootstrap.tfplan
terraform show infra/personal-web/.terraform/personal-web-bootstrap.tfplan
# New stack only:
terraform -chdir=infra/personal-web apply .terraform/personal-web-bootstrap.tfplan
# Existing state:
./infra/scripts/apply.sh personal-web infra/personal-web/.terraform/personal-web-bootstrap.tfplan
```

## 4. Initialize D1 and deploy the Worker

Generate a strong admin token in an ignored secrets file:

```sh
printf 'COMMENT_ADMIN_TOKEN=' >sites/personal-web/.env.production
openssl rand -hex 32 >>sites/personal-web/.env.production
```

After provisioning D1, get its ID once:

```sh
terraform -chdir=infra/personal-web output -raw d1_database_id
```

Replace the all-zero development UUID in `sites/personal-web/wrangler.jsonc` with this
real database ID and commit the configuration. The ID is not a credential.
Do not run remote migration or deployment commands until the real ID is set.
Wrangler then uses the checked-in configuration directly; subsequent application
deployments do not need R2 credentials or access to Terraform state.

Apply the schema and make the first deployment:

```sh
npm run --workspace sites/personal-web cloudflare:d1:migrate
npm run --workspace sites/personal-web cloudflare:deploy:first
```

The first deployment uploads `COMMENT_ADMIN_TOKEN` as a Worker secret. Later
deployments preserve it and use:

```sh
npm run --workspace sites/personal-web cloudflare:deploy
```

For local D1 and Worker development:

```sh
printf 'COMMENT_ADMIN_TOKEN=local-development-only\n' >sites/personal-web/.dev.vars
npm run --workspace sites/personal-web cloudflare:d1:migrate:local
npm run --workspace sites/personal-web cloudflare:dev
```

## 5. Activate DNS and custom domains

Set the nameservers printed by `infra/common` at Namecheap. When the common
output reports `active`, create the custom domains with the normal personal-web plan:

```sh
terraform -chdir=infra/common plan -refresh-only \
  -out=.terraform/common-refresh.tfplan
terraform show infra/common/.terraform/common-refresh.tfplan
./infra/scripts/apply.sh common infra/common/.terraform/common-refresh.tfplan
terraform -chdir=infra/common output zone_status
terraform -chdir=infra/personal-web plan -out=.terraform/personal-web.tfplan
terraform show infra/personal-web/.terraform/personal-web.tfplan
./infra/scripts/apply.sh personal-web infra/personal-web/.terraform/personal-web.tfplan
```

The apply wrapper refuses to apply unless it first uploads a timestamped copy of
the current state to `backups/<stack>/` in R2. Use the same saved-plan pattern and
wrapper for future common changes.

## Routine checks

The following local checks require neither Cloudflare nor R2 credentials.
Use a separate `TF_DATA_DIR` if the stack is already initialized against R2.

```sh
terraform -chdir=infra/common init -backend=false -input=false
terraform -chdir=infra/personal-web init -backend=false -input=false
terraform -chdir=infra/common fmt -check
terraform -chdir=infra/common validate
terraform -chdir=infra/personal-web fmt -check
terraform -chdir=infra/personal-web validate
npm run --workspace sites/personal-web cloudflare:types
npm run --workspace sites/personal-web cloudflare:dry-run
```

R2 backend credentials and Cloudflare API tokens must remain in the environment
or a password manager. Never put them in `backend.hcl`, `.tfvars`, Wrangler
configuration, or source control.
