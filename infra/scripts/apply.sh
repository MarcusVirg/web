#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 2 ]]; then
	echo "Usage: $0 <common|personal-web> <saved-plan>" >&2
	exit 64
fi

stack="$1"
case "$stack" in
	common | personal-web) ;;
	*)
		echo "Stack must be common or personal-web." >&2
		exit 64
		;;
esac

repository_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$repository_directory/infra/scripts/env.sh"
stack_directory="${repository_directory}/infra/${stack}"
plan_path="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"

if [[ ! -f "$plan_path" ]]; then
	echo "Saved plan does not exist: ${plan_path}" >&2
	exit 66
fi

state_backup="$(mktemp "${TMPDIR:-/tmp}/personal-web-${stack}-state.XXXXXX")"
trap 'rm -f "$state_backup"' EXIT

terraform -chdir="$stack_directory" state pull >"$state_backup"
if [[ ! -s "$state_backup" ]]; then
	echo "No existing state to back up. For a verified new stack, follow the initial apply instructions in infra/README.md." >&2
	exit 65
fi

timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
endpoint="https://${CLOUDFLARE_ACCOUNT_ID}.r2.cloudflarestorage.com"
backup_key="backups/${stack}/${timestamp}.tfstate"

aws s3 cp "$state_backup" "s3://${TF_STATE_BUCKET}/${backup_key}" \
	--endpoint-url "$endpoint" \
	--no-progress

echo "Backed up current state to r2://${TF_STATE_BUCKET}/${backup_key}"
terraform -chdir="$stack_directory" apply "$plan_path"
