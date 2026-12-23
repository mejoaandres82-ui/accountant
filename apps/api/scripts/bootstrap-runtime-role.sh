#!/usr/bin/env bash
set -euo pipefail

: "${ACCOUNTING_DATABASE_URL:?ACCOUNTING_DATABASE_URL is required}"
PSQL=(psql "$ACCOUNTING_DATABASE_URL" -X -v ON_ERROR_STOP=1 -q)

login_state="$("${PSQL[@]}" -Atc "
  SELECT CASE
    WHEN rolcanlogin AND rolinherit
      AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole
      AND NOT rolreplication AND NOT rolbypassrls
    THEN 'ready' ELSE 'invalid'
  END
  FROM pg_roles
  WHERE rolname='nodaltra_accounting_login'
")"
if [[ "$login_state" != "ready" ]]; then
  echo "Required role nodaltra_accounting_login is missing or has unsafe attributes. Create it as LOGIN INHERIT, NOSUPERUSER, NOCREATEDB, NOCREATEROLE, NOREPLICATION, NOBYPASSRLS before deployment." >&2
  exit 1
fi

api_runtime_exists="$("${PSQL[@]}" -Atc "SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nodaltra_api_runtime')")"
if [[ "$api_runtime_exists" != "t" ]]; then
  echo "nodaltra_api_runtime is missing. Apply the ordered Accountant migrations first." >&2
  exit 1
fi

"${PSQL[@]}" -c "GRANT nodaltra_api_runtime TO nodaltra_accounting_login"

membership="$("${PSQL[@]}" -Atc "SELECT pg_has_role('nodaltra_accounting_login','nodaltra_api_runtime','MEMBER')")"
if [[ "$membership" != "t" ]]; then
  echo "Runtime role membership verification failed." >&2
  exit 1
fi

echo "ACCOUNTING_RUNTIME_ROLE=PASS"
echo "Dedicated login attributes and inherited API runtime grants verified."
