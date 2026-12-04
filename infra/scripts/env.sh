#!/usr/bin/env bash
# Source this file before running Terraform or Wrangler against Cloudflare.
# Never print credential values or write them into backend configuration.

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
	echo "Source this script: source infra/scripts/env.sh" >&2
	exit 64
fi

for name in CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN R2_KEY_ID R2_KEY_SECRET; do
	if [[ -z "${!name:-}" ]]; then
		echo "Missing required environment variable: $name" >&2
		return 1
	fi
done
unset name

if [[ ! "$CLOUDFLARE_ACCOUNT_ID" =~ ^[0-9a-f]{32}$ ]]; then
	echo "CLOUDFLARE_ACCOUNT_ID must be a 32-character hexadecimal ID." >&2
	return 1
fi

export CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_TOKEN R2_KEY_ID R2_KEY_SECRET
export TF_VAR_cloudflare_account_id="$CLOUDFLARE_ACCOUNT_ID"
export AWS_ACCESS_KEY_ID="$R2_KEY_ID"
export AWS_SECRET_ACCESS_KEY="$R2_KEY_SECRET"
export TF_STATE_BUCKET="infra"
