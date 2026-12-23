#!/usr/bin/env bash
set -euo pipefail

: "${ACCOUNTING_DATABASE_URL:?ACCOUNTING_DATABASE_URL is required}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
MIGRATION_DIR="$ROOT/specification/v4/migrations"

PSQL=(psql "$ACCOUNTING_DATABASE_URL" -X -v ON_ERROR_STOP=1 -q)

ledger_exists="$("${PSQL[@]}" -Atc "SELECT to_regclass('public.nodaltra_schema_migrations') IS NOT NULL")"
if [[ "$ledger_exists" != "t" ]]; then
  # The canonical NODALTRA Supabase Postgres is shared with other services.
  # Only NODALTRA-owned schemas count when deciding whether this app is already
  # installed. Unrelated public/auth/storage tables do not prevent first install.
  app_tables="$("${PSQL[@]}" -Atc "SELECT count(*) FROM information_schema.tables WHERE table_schema = ANY (ARRAY['accounting','assets','assurance','audit','budget','close','config','controls','decision','documents','expenses','governance','government','identity','intake','integrations','inventory','master','onboarding','operations','payables','payroll','platform','platform_update','practice','procurement','receivables','reporting','sales','security','tax','tenancy','treasury','workflow']) AND table_type='BASE TABLE'")"
  if [[ "$app_tables" != "0" ]]; then
    echo "Refusing to bootstrap: NODALTRA application schemas already contain tables but no nodaltra_schema_migrations ledger exists." >&2
    echo "Run the schema reconciliation/baselining process before deploying; no migration was applied." >&2
    exit 1
  fi
  "${PSQL[@]}" -c "CREATE TABLE public.nodaltra_schema_migrations (migration_name text PRIMARY KEY, sha256 char(64) NOT NULL, applied_at timestamptz NOT NULL DEFAULT now())"
fi

shopt -s nullglob
migrations=("$MIGRATION_DIR"/000*.sql)
if [[ ${#migrations[@]} -eq 0 ]]; then
  echo "No ordered SQL migrations found." >&2
  exit 1
fi

for migration in "${migrations[@]}"; do
  name="$(basename "$migration")"
  checksum="$(sha256sum "$migration" | awk '{print $1}')"
  existing="$("${PSQL[@]}" -v migration_name="$name" -Atc "SELECT sha256 FROM public.nodaltra_schema_migrations WHERE migration_name = :'migration_name'")"
  if [[ -n "$existing" ]]; then
    if [[ "$existing" != "$checksum" ]]; then
      echo "Refusing to alter applied migration $name: checksum mismatch." >&2
      exit 1
    fi
    echo "Already applied and checksum verified: $name"
    continue
  fi

  echo "Applying $name"
  "${PSQL[@]}" -f "$migration"
  "${PSQL[@]}" -v migration_name="$name" -v checksum="$checksum" \
    -c "INSERT INTO public.nodaltra_schema_migrations (migration_name,sha256) VALUES (:'migration_name',:'checksum')"
done

echo "POSTGRES_MIGRATIONS=PASS"
