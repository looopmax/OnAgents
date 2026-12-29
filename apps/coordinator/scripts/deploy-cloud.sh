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
    psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261229000300_harden_table_grants.sql
    psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261229000400_global_coordinator.sql
    psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261229000500_relay_and_session_sync.sql
    psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/20261229000600_step_leases_and_device_revocation.sql
  else
    echo "Applying migrations with supabase db push (requires supabase login && supabase link --project-ref $PROJECT_REF)..."
    supabase link --project-ref "$PROJECT_REF"
    supabase db push --yes
  fi
fi

node apps/coordinator/scripts/sync-function.mjs
supabase functions deploy coordinator --project-ref "$PROJECT_REF" --no-verify-jwt
echo "Deployed coordinator: https://$PROJECT_REF.supabase.co/functions/v1/coordinator"
