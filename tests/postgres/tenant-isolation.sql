\set ON_ERROR_STOP on

-- Synthetic-only fixtures. No customer records or secrets.
INSERT INTO tenancy.organizations (id,legal_name,slug,status)
VALUES
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Tenant A Test','tenant-a-test','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Tenant B Test','tenant-b-test','active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO identity.users (id,email,display_name,auth_subject,status)
VALUES
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','accountant-a@example.invalid','Accountant A','test-subject-a','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','contributor-b@example.invalid','Contributor B','test-subject-b','active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO identity.memberships (id,organization_id,user_id,role_key,scopes,status)
VALUES
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa11','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','accountant','{}'::jsonb,'active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb11','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','contributor','{}'::jsonb,'active')
ON CONFLICT DO NOTHING;

-- Runtime role must not be privileged enough to bypass tenant policies or post journals directly.
-- Evaluate object privileges as the migration/test owner, before switching to the restricted role.
DO $$
DECLARE v_super boolean; v_bypass boolean;
BEGIN
  SELECT rolsuper,rolbypassrls INTO v_super,v_bypass FROM pg_roles WHERE rolname='nodaltra_api_runtime';
  IF COALESCE(v_super,true) OR COALESCE(v_bypass,true) THEN
    RAISE EXCEPTION 'API runtime has privileged role attributes';
  END IF;
  IF has_table_privilege('nodaltra_api_runtime','accounting.journal_entries','INSERT') THEN
    RAISE EXCEPTION 'API runtime must not insert journal entries directly';
  END IF;
END $$;

BEGIN;
SET LOCAL ROLE nodaltra_api_runtime;
SELECT * FROM platform.establish_request_context('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid,'test-subject-a');

DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM tenancy.organizations;
  IF v_count <> 1 THEN RAISE EXCEPTION 'Tenant A should see exactly one organization, got %',v_count; END IF;

  SELECT count(*) INTO v_count FROM tenancy.organizations WHERE id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'::uuid;
  IF v_count <> 0 THEN RAISE EXCEPTION 'Tenant A can read Tenant B organization'; END IF;

  IF platform.has_permission('document.create') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Accountant should be able to create documents';
  END IF;
  IF platform.has_permission('payment.release') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Accountant must not receive payment.release by default';
  END IF;
END $$;

-- The API can insert a quarantine record but cannot mark it accepted by policy.
INSERT INTO documents.documents (
 id,organization_id,document_type,source_type,storage_key,mime_type,file_size_bytes,sha256,status,metadata
) VALUES (
 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 'unclassified','test_fixture','tenant/a/test.pdf','application/pdf',5,
 repeat('a',64),'quarantined','{}'::jsonb
);

INSERT INTO documents.external_references (
 id,organization_id,legal_entity_id,document_type,source_provider,source_url,display_name,status,
 submitted_by_user_id,idempotency_key,request_hash
) VALUES (
 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa41','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',NULL,
 'invoice','google_drive','https://drive.google.com/file/d/tenant-a/view','Tenant A invoice',
 'pending_review','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','docref-tenant-a-key-0001',repeat('b',64)
);

INSERT INTO audit.audit_events (
 organization_id,actor_type,actor_id,action,resource_type,resource_id,trace_id,metadata
) VALUES (
 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','user','test-user-a','test.audit.append','test',
 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa31','{}'::jsonb
);

COMMIT;

-- Audit history must reject mutation even for a database owner; corrections use new events.
DO $$
DECLARE v_blocked boolean := false;
BEGIN
  BEGIN
    UPDATE audit.audit_events
       SET action='tampered'
     WHERE resource_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21'::uuid AND action='test.audit.append';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Audit mutation was not blocked'; END IF;
END $$;

BEGIN;
SET LOCAL ROLE nodaltra_api_runtime;
SELECT * FROM platform.establish_request_context('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'::uuid,'test-subject-b');
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM tenancy.organizations;
  IF v_count <> 1 THEN RAISE EXCEPTION 'Tenant B should see exactly one organization, got %',v_count; END IF;

  IF platform.has_permission('document.create') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Contributor should be able to submit documents';
  END IF;
  IF platform.has_permission('journal.post') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Contributor must not receive journal.post';
  END IF;

  SELECT count(*) INTO v_count
    FROM documents.documents
   WHERE organization_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid;
  IF v_count <> 0 THEN RAISE EXCEPTION 'Tenant B can read Tenant A documents'; END IF;
  SELECT count(*) INTO v_count
    FROM documents.external_references
   WHERE organization_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid;
  IF v_count <> 0 THEN RAISE EXCEPTION 'Tenant B can read Tenant A external document references'; END IF;

  INSERT INTO documents.external_references (
   id,organization_id,legal_entity_id,document_type,source_provider,source_url,display_name,status,
   submitted_by_user_id,idempotency_key,request_hash
  ) VALUES (
   'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',NULL,
   'invoice','google_drive','https://drive.google.com/file/d/tenant-b/view','Tenant B invoice',
   'pending_review','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','docref-tenant-b-key-0001',repeat('c',64)
  );

  SELECT count(*) INTO v_count FROM documents.external_references;
  IF v_count <> 1 THEN RAISE EXCEPTION 'Tenant B should only see its own external document reference'; END IF;
END $$;
ROLLBACK;

SELECT 'tenant isolation and role separation checks passed' AS result;
