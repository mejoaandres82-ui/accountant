-- Verify the connection identity is separate from the NOLOGIN application privilege role.
CREATE ROLE nodaltra_accounting_login
  WITH LOGIN INHERIT
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;

GRANT nodaltra_api_runtime TO nodaltra_accounting_login;

DO $$
DECLARE
  v_login pg_roles%ROWTYPE;
  v_runtime pg_roles%ROWTYPE;
BEGIN
  SELECT * INTO STRICT v_login FROM pg_roles WHERE rolname='nodaltra_accounting_login';
  SELECT * INTO STRICT v_runtime FROM pg_roles WHERE rolname='nodaltra_api_runtime';

  IF NOT v_login.rolcanlogin OR NOT v_login.rolinherit
    OR v_login.rolsuper OR v_login.rolcreatedb OR v_login.rolcreaterole
    OR v_login.rolreplication OR v_login.rolbypassrls THEN
    RAISE EXCEPTION 'Dedicated accounting login has unsafe role attributes';
  END IF;

  IF v_runtime.rolcanlogin OR v_runtime.rolsuper OR v_runtime.rolbypassrls THEN
    RAISE EXCEPTION 'nodaltra_api_runtime must remain a NOLOGIN, non-superuser, non-BYPASSRLS role';
  END IF;

  IF NOT pg_has_role('nodaltra_accounting_login','nodaltra_api_runtime','MEMBER') THEN
    RAISE EXCEPTION 'Dedicated login does not inherit nodaltra_api_runtime membership';
  END IF;

  IF NOT has_table_privilege('nodaltra_accounting_login','documents.documents','SELECT') THEN
    RAISE EXCEPTION 'Dedicated login does not inherit the API runtime SELECT privilege';
  END IF;

  RAISE NOTICE 'ACCOUNTING_RUNTIME_LOGIN=PASS';
END $$;
