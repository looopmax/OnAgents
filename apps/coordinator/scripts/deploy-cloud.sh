#!/usr/bin/env bash
set -euo pipefail

PROJECT_REF="${1:-ayfuibribjgawvkhyxpj}"
ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT_DIR"

if ! command -v supabase >/dev/null 2>&1; then
  echo "supabase CLI not found. Run: brew install supabase" >&2
  exit 1
fi

if [ "${SKIP_DB_PUSH:-0}" != "1" ]; then
  if [ -n "${SUPABASE_DB_URL:-}" ] && command -v psql >/dev/null 2>&1; then
    # Keep the connection URI out of process arguments. Stop at the first
    # failure and roll back all migrations in this invocation together.
    python3 apps/coordinator/scripts/apply-migrations.py
  else
    echo "Applying migrations with supabase db push (requires supabase login && supabase link --project-ref $PROJECT_REF)..."
    supabase link --project-ref "$PROJECT_REF"
    supabase db push --yes
  fi
fi

node apps/coordinator/scripts/sync-function.mjs
supabase functions deploy coordinator --project-ref "$PROJECT_REF" --no-verify-jwt
echo "Deployed coordinator: https://$PROJECT_REF.supabase.co/functions/v1/coordinator"
