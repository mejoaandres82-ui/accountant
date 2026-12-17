-- NODALTRA Accounting OS — generated schema baseline

-- Status: development migration; requires execution and review against PostgreSQL before production.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE EXTENSION IF NOT EXISTS citext;

CREATE SCHEMA IF NOT EXISTS platform;

CREATE SCHEMA IF NOT EXISTS "accounting";

CREATE SCHEMA IF NOT EXISTS "assets";

CREATE SCHEMA IF NOT EXISTS "audit";

CREATE SCHEMA IF NOT EXISTS "budget";

CREATE SCHEMA IF NOT EXISTS "close";

CREATE SCHEMA IF NOT EXISTS "config";

CREATE SCHEMA IF NOT EXISTS "controls";

CREATE SCHEMA IF NOT EXISTS "decision";

CREATE SCHEMA IF NOT EXISTS "documents";

CREATE SCHEMA IF NOT EXISTS "expenses";

CREATE SCHEMA IF NOT EXISTS "governance";

CREATE SCHEMA IF NOT EXISTS "government";

CREATE SCHEMA IF NOT EXISTS "identity";

CREATE SCHEMA IF NOT EXISTS "intake";

CREATE SCHEMA IF NOT EXISTS "integrations";

CREATE SCHEMA IF NOT EXISTS "inventory";

CREATE SCHEMA IF NOT EXISTS "master";

CREATE SCHEMA IF NOT EXISTS "operations";

CREATE SCHEMA IF NOT EXISTS "payables";

CREATE SCHEMA IF NOT EXISTS "payroll";

CREATE SCHEMA IF NOT EXISTS "practice";

CREATE SCHEMA IF NOT EXISTS "procurement";

CREATE SCHEMA IF NOT EXISTS "receivables";

CREATE SCHEMA IF NOT EXISTS "reporting";

CREATE SCHEMA IF NOT EXISTS "sales";

CREATE SCHEMA IF NOT EXISTS "tax";

CREATE SCHEMA IF NOT EXISTS "tenancy";

CREATE SCHEMA IF NOT EXISTS "treasury";

CREATE SCHEMA IF NOT EXISTS "workflow";

CREATE TABLE IF NOT EXISTS "tenancy"."organizations" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "legal_name" text NOT NULL,
  "slug" text NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_organizations_status_values" CHECK ("status" IN ('active', 'suspended', 'closed')),
  "country_code" char(2) NOT NULL DEFAULT 'MX',
  "timezone" text NOT NULL DEFAULT 'America/Mexico_City',
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS "identity"."users" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "email" citext NOT NULL,
  "display_name" text NOT NULL,
  "auth_subject" text NOT NULL,
  "mfa_enrolled" boolean NOT NULL DEFAULT false,
  "status" text NOT NULL,
  CONSTRAINT "ck_users_status_values" CHECK ("status" IN ('active', 'invited', 'disabled')),
  "created_at" timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS "identity"."memberships" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "role_key" text NOT NULL,
  "scopes" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "status" text NOT NULL,
  CONSTRAINT "ck_memberships_status_values" CHECK ("status" IN ('invited', 'active', 'revoked')),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_memberships_organization_id_user_id_role_key" UNIQUE ("organization_id", "user_id", "role_key"),
  CONSTRAINT "uq_memberships_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tenancy"."legal_entities" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_name" text NOT NULL,
  "rfc" varchar(13) NOT NULL,
  "entity_type" text NOT NULL,
  "tax_regime_code" text,
  "tax_postal_code" varchar(5),
  "country_code" char(2) NOT NULL DEFAULT 'MX',
  "functional_currency" char(3) NOT NULL DEFAULT 'MXN',
  "accounting_framework" text NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_legal_entities_status_values" CHECK ("status" IN ('active', 'inactive')),
  "effective_from" date NOT NULL,
  "effective_to" date,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_legal_entities_organization_id_rfc" UNIQUE ("organization_id", "rfc"),
  CONSTRAINT "uq_legal_entities_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "config"."accounting_periods" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "period_code" text NOT NULL,
  "starts_on" date NOT NULL,
  "ends_on" date NOT NULL,
  CONSTRAINT "ck_accounting_periods_date_range" CHECK ("ends_on" IS NULL OR "ends_on" >= "starts_on"),
  "status" text NOT NULL,
  CONSTRAINT "ck_accounting_periods_status_values" CHECK ("status" IN ('open', 'soft_closed', 'closed')),
  "closed_at" timestamptz,
  "closed_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_accounting_periods_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "master"."counterparties" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid,
  "counterparty_type" text NOT NULL,
  "legal_name" text NOT NULL,
  "rfc" varchar(13),
  "email" citext,
  "status" text NOT NULL,
  CONSTRAINT "ck_counterparties_status_values" CHECK ("status" IN ('active', 'blocked', 'archived')),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_counterparties_organization_id_counterparty_type_rfc" UNIQUE ("organization_id", "counterparty_type", "rfc"),
  CONSTRAINT "uq_counterparties_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "identity"."participants" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "user_id" uuid,
  "participant_type" text NOT NULL,
  "display_name" text NOT NULL,
  "email" citext,
  "phone_e164" varchar(20),
  "status" text NOT NULL,
  CONSTRAINT "ck_participants_status_values" CHECK ("status" IN ('invited', 'active', 'blocked')),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_participants_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "identity"."participant_profile_versions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "participant_id" uuid NOT NULL,
  "profile_type" text NOT NULL,
  "payload" jsonb NOT NULL,
  "source_type" text NOT NULL,
  "source_document_id" uuid,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "verification_status" text NOT NULL,
  CONSTRAINT "ck_participant_profile_versions_verification_status_val" CHECK ("verification_status" IN ('unverified', 'verified', 'rejected', 'expired')),
  "confirmed_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_participant_profile_versions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "documents"."documents" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid,
  "document_type" text NOT NULL,
  "source_type" text NOT NULL,
  "storage_key" text NOT NULL,
  "mime_type" text NOT NULL,
  "file_size_bytes" bigint NOT NULL,
  CONSTRAINT "ck_documents_file_size_bytes_positive" CHECK ("file_size_bytes" > 0),
  "sha256" char(64) NOT NULL,
  "received_at" timestamptz NOT NULL DEFAULT now(),
  "document_date" date,
  "status" text NOT NULL,
  CONSTRAINT "ck_documents_status_values" CHECK ("status" IN ('quarantined', 'accepted', 'rejected', 'archived')),
  "uploaded_by_participant_id" uuid,
  "metadata" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_documents_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "documents"."document_extractions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "document_id" uuid NOT NULL,
  "extractor" text NOT NULL,
  "extractor_version" text NOT NULL,
  "payload" jsonb NOT NULL,
  "confidence_map" jsonb NOT NULL,
  "review_status" text NOT NULL,
  CONSTRAINT "ck_document_extractions_review_status_values" CHECK ("review_status" IN ('pending', 'accepted', 'corrected', 'rejected')),
  "reviewed_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_document_extractions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."form_schemas" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "form_key" text NOT NULL,
  "version" integer NOT NULL,
  CONSTRAINT "ck_form_schemas_version_positive" CHECK ("version" > 0),
  "operation_type" text NOT NULL,
  "schema_json" jsonb NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_form_schemas_status_values" CHECK ("status" IN ('draft', 'approved', 'retired')),
  "approved_by" uuid,
  "effective_from" timestamptz,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_form_schemas_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."data_requests" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid,
  "participant_id" uuid NOT NULL,
  "transaction_id" uuid,
  "requirement_code" text NOT NULL,
  "requested_payload" jsonb NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_data_requests_status_values" CHECK ("status" IN ('open', 'sent', 'received', 'validated', 'expired', 'cancelled')),
  "due_at" timestamptz,
  "last_notified_at" timestamptz,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_data_requests_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."submissions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "form_schema_id" uuid NOT NULL,
  "participant_id" uuid NOT NULL,
  "request_id" uuid,
  "answers" jsonb NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_submissions_status_values" CHECK ("status" IN ('received', 'validating', 'accepted', 'rejected', 'needs_changes')),
  "submitted_at" timestamptz NOT NULL DEFAULT now(),
  "validated_at" timestamptz,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_submissions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "operations"."economic_events" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "event_type" text NOT NULL,
  "occurred_at" timestamptz NOT NULL,
  "counterparty_id" uuid,
  "description" text NOT NULL,
  "source_system" text NOT NULL,
  "source_reference" text,
  "status" text NOT NULL,
  CONSTRAINT "ck_economic_events_status_values" CHECK ("status" IN ('captured', 'validated', 'processed', 'disputed')),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_economic_events_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "operations"."transactions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "economic_event_id" uuid NOT NULL,
  "transaction_type" text NOT NULL,
  "transaction_number" text NOT NULL,
  "transaction_date" date NOT NULL,
  "currency_code" char(3) NOT NULL,
  "gross_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_transactions_gross_amount_nonnegative" CHECK ("gross_amount" >= 0),
  "status" text NOT NULL,
  CONSTRAINT "ck_transactions_status_values" CHECK ("status" IN ('draft', 'validating', 'pending_approval', 'approved', 'posted', 'settled', 'blocked', 'cancelled')),
  "idempotency_key" text NOT NULL,
  "config_snapshot" jsonb NOT NULL,
  "created_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_transactions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "workflow"."workflow_cases" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid,
  "transaction_id" uuid,
  "workflow_type" text NOT NULL,
  "definition_version" text NOT NULL,
  "state" text NOT NULL,
  "current_step" text,
  "started_at" timestamptz NOT NULL DEFAULT now(),
  "completed_at" timestamptz,
  "required_checkpoints" jsonb NOT NULL DEFAULT '[]'::jsonb,
  "checkpoint_snapshot" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "approval_policy_version" text NOT NULL,
  "approval_policy_id" uuid,
  "initiator_user_id" uuid,
  "preparer_user_id" uuid,
  "decision_required" boolean NOT NULL DEFAULT false,
  "decision_case_id" uuid,
  CONSTRAINT "uq_workflow_cases_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "workflow"."approvals" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "workflow_case_id" uuid NOT NULL,
  "step_key" text NOT NULL,
  "approver_user_id" uuid NOT NULL,
  "decision" text NOT NULL,
  "decision_reason" text,
  "policy_version" text NOT NULL,
  "decided_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_approvals_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "controls"."rule_versions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid,
  "rule_key" text NOT NULL,
  "version" integer NOT NULL,
  "domain" text NOT NULL,
  "jurisdiction" text NOT NULL,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "definition" jsonb NOT NULL,
  "source_reference" text NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_rule_versions_status_values" CHECK ("status" IN ('draft', 'tested', 'approved', 'active', 'retired')),
  "approved_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_rule_versions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "controls"."validation_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid,
  "checkpoint_key" text NOT NULL,
  "rule_version_id" uuid,
  "status" text NOT NULL,
  CONSTRAINT "ck_validation_runs_status_values" CHECK ("status" IN ('pass', 'warn', 'review', 'block', 'not_applicable')),
  "severity" text NOT NULL,
  "result_payload" jsonb NOT NULL,
  "executed_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_validation_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "controls"."exceptions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "transaction_id" uuid,
  "validation_run_id" uuid,
  "exception_code" text NOT NULL,
  "severity" text NOT NULL,
  "root_cause" text,
  "assigned_to" uuid,
  "status" text NOT NULL,
  CONSTRAINT "ck_exceptions_status_values" CHECK ("status" IN ('open', 'investigating', 'remediation', 'verified', 'closed')),
  "resolution_payload" jsonb,
  "verified_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "closed_at" timestamptz,
  CONSTRAINT "uq_exceptions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "accounting"."chart_accounts" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "account_code" text NOT NULL,
  "account_name" text NOT NULL,
  "parent_account_id" uuid,
  "account_type" text NOT NULL,
  "normal_balance" text NOT NULL,
  "allow_posting" boolean NOT NULL DEFAULT true,
  "effective_from" date NOT NULL,
  "effective_to" date,
  CONSTRAINT "uq_chart_accounts_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "accounting"."journal_entries" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "period_id" uuid NOT NULL,
  "transaction_id" uuid NOT NULL,
  "entry_number" text NOT NULL,
  "entry_date" date NOT NULL,
  "description" text NOT NULL,
  "currency_code" char(3) NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_journal_entries_status_values" CHECK ("status" IN ('draft', 'approved', 'posted', 'reversed')),
  "rule_snapshot" jsonb NOT NULL,
  "posted_at" timestamptz,
  "posted_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "posting_key" text,
  "decision_case_id" uuid,
  "source_snapshot_hash" char(64),
  "approved_by" uuid,
  "approved_at" timestamptz,
  CONSTRAINT "uq_journal_entries_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "accounting"."journal_lines" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "journal_entry_id" uuid NOT NULL,
  "line_no" integer NOT NULL,
  "account_id" uuid NOT NULL,
  "description" text,
  "debit" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_journal_lines_debit_nonnegative" CHECK ("debit" >= 0),
  "credit" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_journal_lines_credit_nonnegative" CHECK ("credit" >= 0),
  "currency_code" char(3) NOT NULL,
  "cost_center_id" uuid,
  "counterparty_id" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_currency_code" char(3),
  "transaction_debit" numeric(20,6),
  CONSTRAINT "ck_journal_lines_transaction_debit_nonnegative" CHECK ("transaction_debit" >= 0),
  "transaction_credit" numeric(20,6),
  CONSTRAINT "ck_journal_lines_transaction_credit_nonnegative" CHECK ("transaction_credit" >= 0),
  "exchange_rate" numeric(20,10),
  CONSTRAINT "ck_journal_lines_exchange_rate_positive" CHECK ("exchange_rate" > 0),
  "exchange_rate_source" text,
  "exchange_rate_date" date,
  CONSTRAINT "ck_journal_lines_explicit" CHECK ((debit = 0 AND credit > 0) OR (credit = 0 AND debit > 0)),
  CONSTRAINT "ck_journal_lines_transaction_currency_consistency" CHECK ((transaction_currency_code IS NULL AND transaction_debit IS NULL AND transaction_credit IS NULL AND exchange_rate IS NULL AND exchange_rate_source IS NULL AND exchange_rate_date IS NULL) OR (transaction_currency_code IS NOT NULL AND transaction_debit IS NOT NULL AND transaction_credit IS NOT NULL AND exchange_rate IS NOT NULL AND exchange_rate > 0 AND exchange_rate_source IS NOT NULL AND exchange_rate_date IS NOT NULL AND ((transaction_debit = 0 AND transaction_credit > 0) OR (transaction_credit = 0 AND transaction_debit > 0)))),
  CONSTRAINT "uq_journal_lines_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "treasury"."bank_accounts" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "bank_name" text NOT NULL,
  "account_reference_masked" text NOT NULL,
  "currency_code" char(3) NOT NULL,
  "verification_status" text NOT NULL,
  CONSTRAINT "ck_bank_accounts_verification_status_values" CHECK ("verification_status" IN ('unverified', 'verified', 'blocked')),
  "effective_from" date NOT NULL,
  "effective_to" date,
  CONSTRAINT "uq_bank_accounts_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "treasury"."bank_transactions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "bank_account_id" uuid NOT NULL,
  "external_reference" text,
  "booking_date" date NOT NULL,
  "value_date" date,
  "amount" numeric(20,6) NOT NULL,
  "currency_code" char(3) NOT NULL,
  "description" text NOT NULL,
  "source_batch_id" uuid NOT NULL,
  "dedupe_key" text NOT NULL,
  "match_status" text NOT NULL,
  CONSTRAINT "uq_bank_transactions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "treasury"."reconciliation_matches" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "bank_transaction_id" uuid NOT NULL,
  "transaction_id" uuid,
  "journal_line_id" uuid,
  "matched_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_reconciliation_matches_matched_amount_positive" CHECK ("matched_amount" > 0),
  "match_method" text NOT NULL,
  "confidence" numeric(5,4),
  CONSTRAINT "ck_reconciliation_matches_confidence_range" CHECK ("confidence" >= 0 AND "confidence" <= 1),
  "status" text NOT NULL,
  CONSTRAINT "ck_reconciliation_matches_status_values" CHECK ("status" IN ('proposed', 'approved', 'reversed')),
  "approved_by" uuid,
  CONSTRAINT "uq_reconciliation_matches_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "integrations"."inbox_events" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "provider" text NOT NULL,
  "external_event_id" text NOT NULL,
  "payload_hash" char(64) NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_inbox_events_status_values" CHECK ("status" IN ('received', 'processing', 'processed', 'failed')),
  "received_at" timestamptz NOT NULL DEFAULT now(),
  "processed_at" timestamptz,
  CONSTRAINT "uq_inbox_events_organization_id_provider_external_event" UNIQUE ("organization_id", "provider", "external_event_id"),
  CONSTRAINT "uq_inbox_events_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "integrations"."outbox_events" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "aggregate_type" text NOT NULL,
  "aggregate_id" uuid NOT NULL,
  "event_type" text NOT NULL,
  "payload" jsonb NOT NULL,
  "occurred_at" timestamptz NOT NULL DEFAULT now(),
  "published_at" timestamptz,
  "attempt_count" integer NOT NULL DEFAULT 0,
  CONSTRAINT "uq_outbox_events_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "audit"."audit_events" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "actor_type" text NOT NULL,
  "actor_id" text,
  "action" text NOT NULL,
  "resource_type" text NOT NULL,
  "resource_id" uuid,
  "before_hash" char(64),
  "after_hash" char(64),
  "trace_id" uuid NOT NULL,
  "occurred_at" timestamptz NOT NULL DEFAULT now(),
  "metadata" jsonb NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT "uq_audit_events_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tax"."tax_calculation_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "period_id" uuid NOT NULL,
  "tax_type" text NOT NULL,
  "rule_version_id" uuid NOT NULL,
  "input_snapshot" jsonb NOT NULL,
  "result_snapshot" jsonb NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_tax_calculation_runs_status_values" CHECK ("status" IN ('draft', 'reviewed', 'approved', 'filed')),
  "reviewed_by" uuid,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_tax_calculation_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payroll"."payroll_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "period_start" date NOT NULL,
  "period_end" date NOT NULL,
  "rule_set_version" text NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_payroll_runs_status_values" CHECK ("status" IN ('draft', 'calculated', 'reviewed', 'approved', 'paid', 'closed')),
  "gross_total" numeric(20,6) NOT NULL DEFAULT 0,
  "deduction_total" numeric(20,6) NOT NULL DEFAULT 0,
  "net_total" numeric(20,6) NOT NULL DEFAULT 0,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_payroll_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payroll"."payroll_items" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "payroll_run_id" uuid NOT NULL,
  "employee_counterparty_id" uuid NOT NULL,
  "concept_code" text NOT NULL,
  "quantity" numeric(20,6),
  "rate" numeric(20,6),
  "amount" numeric(20,6) NOT NULL,
  "tax_treatment" text NOT NULL,
  CONSTRAINT "uq_payroll_items_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "inventory"."stock_movements" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "item_id" uuid NOT NULL,
  "warehouse_id" uuid NOT NULL,
  "movement_type" text NOT NULL,
  "quantity" numeric(20,6) NOT NULL,
  "unit_code" text NOT NULL,
  "unit_cost" numeric(20,6),
  "source_transaction_id" uuid,
  "occurred_at" timestamptz NOT NULL,
  CONSTRAINT "uq_stock_movements_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "assets"."fixed_assets" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "asset_tag" text NOT NULL,
  "description" text NOT NULL,
  "acquisition_transaction_id" uuid,
  "capitalized_cost" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_fixed_assets_capitalized_cost_nonnegative" CHECK ("capitalized_cost" >= 0),
  "acquired_on" date NOT NULL,
  "placed_in_service_on" date,
  "useful_life_months" integer,
  CONSTRAINT "ck_fixed_assets_useful_life_months_positive" CHECK ("useful_life_months" > 0),
  "depreciation_method" text NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_fixed_assets_status_values" CHECK ("status" IN ('active', 'impaired', 'disposed')),
  CONSTRAINT "uq_fixed_assets_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "budget"."budget_lines" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "budget_id" uuid NOT NULL,
  "line_code" text NOT NULL,
  "period_id" uuid NOT NULL,
  "cost_center_id" uuid,
  "approved_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_budget_lines_approved_amount_nonnegative" CHECK ("approved_amount" >= 0),
  "committed_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "recognized_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "paid_amount" numeric(20,6) NOT NULL DEFAULT 0,
  CONSTRAINT "uq_budget_lines_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "decision"."decision_cases" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "case_number" text NOT NULL,
  "decision_type" text NOT NULL,
  "source_transaction_id" uuid,
  "source_exception_id" uuid,
  "period_id" uuid,
  "priority" text NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "ck_decision_cases_status_values" CHECK ("status" IN ('Draft', 'awaiting_info', 'ready', 'in_review', 'decided', 'stale', 'escalated', 'closed')),
  "question" text NOT NULL,
  "summary" text NOT NULL,
  "evidence_snapshot" jsonb NOT NULL,
  "evidence_hash" text NOT NULL,
  "rule_snapshot" jsonb NOT NULL,
  "impact_snapshot" jsonb NOT NULL,
  "alternatives" jsonb NOT NULL,
  "assumptions" jsonb NOT NULL,
  "decision_owner_id" uuid,
  "due_at" timestamptz,
  "decided_at" timestamptz,
  "decision_code" text,
  "decision_reason" text,
  "decided_by" uuid,
  "snapshot_hash" char(64) NOT NULL,
  CONSTRAINT "uq_decision_cases_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "decision"."decision_events" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "decision_case_id" uuid NOT NULL,
  "event_type" text NOT NULL,
  "actor_id" uuid,
  "payload" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "occurred_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "uq_decision_events_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "decision"."decision_approvals" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "decision_case_id" uuid NOT NULL,
  "approver_id" uuid NOT NULL,
  "approval_role" text NOT NULL,
  "status" text NOT NULL,
  "reason" text,
  "decided_at" timestamptz,
  "sequence_no" integer NOT NULL,
  CONSTRAINT "ck_decision_approvals_sequence_no_positive" CHECK ("sequence_no" > 0),
  CONSTRAINT "uq_decision_approvals_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "governance"."authority_sources" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "authority_code" text NOT NULL,
  "title" text NOT NULL,
  "source_type" text NOT NULL,
  "jurisdiction" text NOT NULL,
  "source_url" text NOT NULL,
  "published_on" date,
  "retrieved_at" timestamptz NOT NULL,
  "content_hash" text NOT NULL,
  "effective_from" date,
  "effective_to" date,
  "license_status" text NOT NULL,
  "verification_status" text NOT NULL,
  "verified_by" uuid,
  CONSTRAINT "uq_authority_sources_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "governance"."rule_definitions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "rule_key" text NOT NULL,
  "domain" text NOT NULL,
  "description" text NOT NULL,
  "applicability_schema" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "owner_role" text NOT NULL,
  "risk_level" text NOT NULL,
  CONSTRAINT "uq_rule_definitions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "governance"."rule_versions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "rule_definition_id" uuid NOT NULL,
  "version_number" integer NOT NULL,
  CONSTRAINT "ck_rule_versions_version_number_positive" CHECK ("version_number" > 0),
  "source_id" uuid NOT NULL,
  "source_locator" text NOT NULL,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "input_schema" jsonb NOT NULL,
  "preconditions" jsonb NOT NULL,
  "logic_dsl" jsonb NOT NULL,
  "outputs_schema" jsonb NOT NULL,
  "rounding_policy" jsonb NOT NULL,
  "test_suite_ref" text NOT NULL,
  "status" text NOT NULL,
  "approved_by_domain" uuid,
  "approved_by_legal" uuid,
  "approved_by_engineering" uuid,
  "release_signature" text,
  CONSTRAINT "uq_rule_versions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "governance"."regulatory_change_cases" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "source_id" uuid NOT NULL,
  "change_summary" text NOT NULL,
  "affected_domains" jsonb NOT NULL,
  "impact_assessment" jsonb NOT NULL,
  "status" text NOT NULL,
  "assigned_to" uuid,
  "due_at" date,
  "closed_at" timestamptz,
  CONSTRAINT "uq_regulatory_change_cases_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."participant_data_owners" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "participant_id" uuid NOT NULL,
  "field_key" text NOT NULL,
  "owner_role" text NOT NULL,
  "owner_user_id" uuid,
  "valid_from" date NOT NULL,
  "valid_to" date,
  CONSTRAINT "uq_participant_data_owners_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."submission_answers" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "submission_id" uuid NOT NULL,
  "field_key" text NOT NULL,
  "value_json" jsonb,
  "value_text" text,
  "source_type" text NOT NULL,
  "source_document_id" uuid,
  "extraction_id" uuid,
  "confirmed_by" uuid,
  "validation_status" text NOT NULL,
  CONSTRAINT "uq_submission_answers_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."missing_requirements" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid NOT NULL,
  "field_key" text NOT NULL,
  "requirement_type" text NOT NULL,
  "owner_participant_id" uuid,
  "owner_user_id" uuid,
  "status" text NOT NULL,
  "due_at" timestamptz,
  "resolved_at" timestamptz,
  "resolution_evidence_id" uuid,
  CONSTRAINT "uq_missing_requirements_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "documents"."document_relations" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "source_document_id" uuid NOT NULL,
  "target_document_id" uuid NOT NULL,
  "relation_type" text NOT NULL,
  "created_by" uuid,
  CONSTRAINT "uq_document_relations_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "documents"."document_storage_objects" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "document_id" uuid NOT NULL,
  "bucket" text NOT NULL,
  "object_key" text NOT NULL,
  "sha256" text NOT NULL,
  "mime_type" text NOT NULL,
  "byte_size" bigint NOT NULL,
  CONSTRAINT "ck_document_storage_objects_byte_size_positive" CHECK ("byte_size" > 0),
  "encryption_key_ref" text NOT NULL,
  "retention_until" date,
  "legal_hold" boolean NOT NULL DEFAULT false,
  CONSTRAINT "uq_document_storage_objects_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "workflow"."workflow_tasks" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "workflow_case_id" uuid NOT NULL,
  "task_key" text NOT NULL,
  "assignee_user_id" uuid,
  "assignee_role" text,
  "status" text NOT NULL,
  "input_ref" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "output_ref" jsonb,
  "due_at" timestamptz,
  "completed_at" timestamptz,
  CONSTRAINT "uq_workflow_tasks_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "workflow"."approval_policies" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "policy_key" text NOT NULL,
  "version_number" integer NOT NULL,
  CONSTRAINT "ck_approval_policies_version_number_positive" CHECK ("version_number" > 0),
  "scope" jsonb NOT NULL,
  "approval_steps" jsonb NOT NULL,
  "sod_constraints" jsonb NOT NULL,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "approved_by" uuid NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "uq_approval_policies_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "controls"."control_definitions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "control_key" text NOT NULL,
  "domain" text NOT NULL,
  "risk_statement" text NOT NULL,
  "control_type" text NOT NULL,
  "execution_mode" text NOT NULL,
  "severity" text NOT NULL,
  "blocking_policy" text NOT NULL,
  "owner_role" text NOT NULL,
  "test_suite_ref" text NOT NULL,
  CONSTRAINT "uq_control_definitions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "controls"."corrective_actions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "exception_id" uuid NOT NULL,
  "root_cause_code" text NOT NULL,
  "action_plan" text NOT NULL,
  "assigned_to" uuid NOT NULL,
  "due_at" timestamptz NOT NULL,
  "evidence_refs" jsonb NOT NULL,
  "verified_by" uuid,
  "verified_at" timestamptz,
  "status" text NOT NULL,
  CONSTRAINT "uq_corrective_actions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "accounting"."subledger_balances" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "period_id" uuid NOT NULL,
  "subledger_type" text NOT NULL,
  "control_account_id" uuid NOT NULL,
  "subledger_amount" numeric(20,6) NOT NULL,
  "gl_amount" numeric(20,6) NOT NULL,
  "difference_amount" numeric(20,6) NOT NULL,
  "reconciliation_status" text NOT NULL,
  CONSTRAINT "uq_subledger_balances_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "accounting"."journal_reversals" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "original_entry_id" uuid NOT NULL,
  "reversal_entry_id" uuid NOT NULL,
  "reason" text NOT NULL,
  "approved_by" uuid NOT NULL,
  CONSTRAINT "uq_journal_reversals_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "sales"."sales_documents" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid NOT NULL,
  "document_kind" text NOT NULL,
  "customer_id" uuid NOT NULL,
  "issue_date" date NOT NULL,
  "due_date" date,
  "currency_code" char(3) NOT NULL,
  "subtotal" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_sales_documents_subtotal_nonnegative" CHECK ("subtotal" >= 0),
  "tax_total" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_sales_documents_tax_total_nonnegative" CHECK ("tax_total" >= 0),
  "total" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_sales_documents_total_nonnegative" CHECK ("total" >= 0),
  "cfdi_uuid" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_sales_documents_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "procurement"."purchase_documents" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid,
  "supplier_id" uuid NOT NULL,
  "document_kind" text NOT NULL,
  "document_number" text,
  "document_date" date,
  "currency_code" char(3),
  "subtotal" numeric(20,6),
  CONSTRAINT "ck_purchase_documents_subtotal_nonnegative" CHECK ("subtotal" >= 0),
  "tax_total" numeric(20,6),
  CONSTRAINT "ck_purchase_documents_tax_total_nonnegative" CHECK ("tax_total" >= 0),
  "total" numeric(20,6),
  CONSTRAINT "ck_purchase_documents_total_nonnegative" CHECK ("total" >= 0),
  "matched_status" text NOT NULL,
  CONSTRAINT "uq_purchase_documents_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "expenses"."expense_reports" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "participant_id" uuid NOT NULL,
  "transaction_id" uuid,
  "expense_type" text NOT NULL,
  "business_purpose" text NOT NULL,
  "incurred_on" date NOT NULL,
  "amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_expense_reports_amount_positive" CHECK ("amount" > 0),
  "currency_code" char(3) NOT NULL,
  "project_ref" text,
  "cost_center_ref" text,
  "status" text NOT NULL,
  CONSTRAINT "uq_expense_reports_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "receivables"."receivable_items" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid NOT NULL,
  "customer_id" uuid NOT NULL,
  "document_id" uuid,
  "original_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_receivable_items_original_amount_nonnegative" CHECK ("original_amount" >= 0),
  "open_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_receivable_items_open_amount_nonnegative" CHECK ("open_amount" >= 0),
  "due_date" date,
  "status" text NOT NULL,
  CONSTRAINT "uq_receivable_items_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payables"."payable_items" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid NOT NULL,
  "supplier_id" uuid NOT NULL,
  "document_id" uuid,
  "original_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_payable_items_original_amount_nonnegative" CHECK ("original_amount" >= 0),
  "open_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_payable_items_open_amount_nonnegative" CHECK ("open_amount" >= 0),
  "due_date" date,
  "status" text NOT NULL,
  CONSTRAINT "uq_payable_items_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "treasury"."payment_orders" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid NOT NULL,
  "bank_account_id" uuid NOT NULL,
  "beneficiary_counterparty_id" uuid NOT NULL,
  "beneficiary_account_fingerprint" text NOT NULL,
  "amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_payment_orders_amount_positive" CHECK ("amount" > 0),
  "currency_code" char(3) NOT NULL,
  "scheduled_on" date,
  "status" text NOT NULL,
  "external_reference" text,
  CONSTRAINT "uq_payment_orders_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payroll"."employees" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "counterparty_id" uuid NOT NULL,
  "employee_number" text NOT NULL,
  "hire_date" date NOT NULL,
  "termination_date" date,
  "employment_status" text NOT NULL,
  "salary_profile" jsonb NOT NULL,
  "sensitive_data_ref" text,
  CONSTRAINT "uq_employees_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payroll"."payroll_incidents" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "employee_id" uuid NOT NULL,
  "incident_type" text NOT NULL,
  "starts_on" date NOT NULL,
  "ends_on" date,
  "quantity" numeric(16,4),
  "evidence_document_id" uuid,
  "approved_by" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_payroll_incidents_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "inventory"."items" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "sku" text NOT NULL,
  "description" text NOT NULL,
  "unit_of_measure" text NOT NULL,
  "item_type" text NOT NULL,
  "valuation_method" text NOT NULL,
  "is_active" boolean NOT NULL DEFAULT true,
  CONSTRAINT "uq_items_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "inventory"."warehouses" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "warehouse_code" text NOT NULL,
  "name" text NOT NULL,
  "location_ref" text,
  "is_active" boolean NOT NULL DEFAULT true,
  CONSTRAINT "uq_warehouses_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "budget"."budgets" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "budget_code" text NOT NULL,
  "name" text NOT NULL,
  "fiscal_year" integer NOT NULL,
  "version_number" integer NOT NULL,
  CONSTRAINT "ck_budgets_version_number_positive" CHECK ("version_number" > 0),
  "status" text NOT NULL,
  "approved_by" uuid,
  "approved_at" timestamptz,
  CONSTRAINT "uq_budgets_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "config"."dimensions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "dimension_type" text NOT NULL,
  "dimension_code" text NOT NULL,
  "name" text NOT NULL,
  "parent_id" uuid,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "is_active" boolean NOT NULL DEFAULT true,
  CONSTRAINT "uq_dimensions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "config"."module_configurations" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "module_key" text NOT NULL,
  "configuration_key" text NOT NULL,
  "configuration_value" jsonb NOT NULL,
  "version_number" integer NOT NULL,
  CONSTRAINT "ck_module_configurations_version_number_positive" CHECK ("version_number" > 0),
  "effective_from" date NOT NULL,
  "effective_to" date,
  "approved_by" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_module_configurations_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "close"."close_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "period_id" uuid NOT NULL,
  "close_type" text NOT NULL,
  "status" text NOT NULL,
  "readiness_snapshot" jsonb NOT NULL,
  "started_by" uuid NOT NULL,
  "approved_by" uuid,
  "locked_at" timestamptz,
  CONSTRAINT "uq_close_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "close"."close_checklist_items" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "close_run_id" uuid NOT NULL,
  "requirement_key" text NOT NULL,
  "source_module" text NOT NULL,
  "status" text NOT NULL,
  "evidence_refs" jsonb NOT NULL,
  "evaluated_at" timestamptz NOT NULL DEFAULT now(),
  "blocking" boolean NOT NULL DEFAULT true,
  CONSTRAINT "uq_close_checklist_items_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "reporting"."report_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "report_type" text NOT NULL,
  "period_id" uuid,
  "ledger_snapshot_id" text NOT NULL,
  "parameter_snapshot" jsonb NOT NULL,
  "output_document_id" uuid,
  "status" text NOT NULL,
  "generated_by" uuid,
  CONSTRAINT "uq_report_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "integrations"."external_connections" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "provider_key" text NOT NULL,
  "connection_type" text NOT NULL,
  "scopes" jsonb NOT NULL,
  "secret_ref" text,
  "status" text NOT NULL,
  "last_success_at" timestamptz,
  "last_error_code" text,
  CONSTRAINT "uq_external_connections_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "governance"."module_contracts" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "module_key" text NOT NULL,
  "contract_version" text NOT NULL,
  "input_schema_ref" text NOT NULL,
  "output_schema_ref" text NOT NULL,
  "required_checkpoints" jsonb NOT NULL,
  "dependencies" jsonb NOT NULL,
  "invariants" jsonb NOT NULL,
  "acceptance_suite_ref" text NOT NULL,
  "status" text NOT NULL,
  "approved_by" uuid,
  CONSTRAINT "uq_module_contracts_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "intake"."participant_consents" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "participant_id" uuid NOT NULL,
  "purpose_key" text NOT NULL,
  "notice_version" text NOT NULL,
  "legal_basis" text NOT NULL,
  "consent_status" text NOT NULL,
  "captured_at" timestamptz NOT NULL,
  "proof_document_id" uuid,
  "withdrawn_at" timestamptz,
  CONSTRAINT "uq_participant_consents_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "identity"."participant_roles" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "participant_id" uuid NOT NULL,
  "role_key" text NOT NULL,
  "scope" jsonb NOT NULL,
  "valid_from" date NOT NULL,
  "valid_to" date,
  "granted_by" uuid NOT NULL,
  CONSTRAINT "uq_participant_roles_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "decision"."decision_comments" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "decision_case_id" uuid NOT NULL,
  "author_id" uuid NOT NULL,
  "comment_type" text NOT NULL,
  "body" text NOT NULL,
  "evidence_refs" jsonb NOT NULL DEFAULT '[]'::jsonb,
  CONSTRAINT "uq_decision_comments_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "controls"."checkpoint_definitions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "checkpoint_key" text NOT NULL,
  "module_key" text NOT NULL,
  "stage" text NOT NULL,
  "evaluation_schema" jsonb NOT NULL,
  "pass_condition" jsonb NOT NULL,
  "failure_behavior" text NOT NULL,
  "owner_role" text NOT NULL,
  "test_suite_ref" text NOT NULL,
  CONSTRAINT "uq_checkpoint_definitions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "audit"."decision_audit_snapshots" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "decision_case_id" uuid NOT NULL,
  "snapshot_hash" text NOT NULL,
  "payload" jsonb NOT NULL,
  "created_for_user_id" uuid NOT NULL,
  CONSTRAINT "uq_decision_audit_snapshots_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tax"."tax_period_obligations" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "period_id" uuid NOT NULL,
  "obligation_key" text NOT NULL,
  "due_date" date NOT NULL,
  "status" text NOT NULL,
  "source_rule_version_id" uuid NOT NULL,
  "responsible_user_id" uuid,
  "filed_at" timestamptz,
  "acknowledgment_document_id" uuid,
  CONSTRAINT "uq_tax_period_obligations_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tax"."tax_workpapers" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "calculation_run_id" uuid NOT NULL,
  "workpaper_key" text NOT NULL,
  "input_snapshot" jsonb NOT NULL,
  "formula_version" text NOT NULL,
  "result_amount" numeric(20,6) NOT NULL,
  "reconciliation_result" jsonb NOT NULL,
  "review_status" text NOT NULL,
  "reviewed_by" uuid,
  CONSTRAINT "uq_tax_workpapers_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tax"."tax_return_submissions" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "obligation_id" uuid NOT NULL,
  "calculation_run_id" uuid NOT NULL,
  "submission_channel" text NOT NULL,
  "submission_reference" text,
  "submitted_at" timestamptz,
  "acknowledgment_document_id" uuid,
  "payment_reference" text,
  "status" text NOT NULL,
  "authorized_by" uuid,
  CONSTRAINT "uq_tax_return_submissions_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payroll"."social_security_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "payroll_run_id" uuid NOT NULL,
  "period_start" date NOT NULL,
  "period_end" date NOT NULL,
  "system_code" text NOT NULL,
  "source_version" text NOT NULL,
  "calculation_snapshot" jsonb NOT NULL,
  "total_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_social_security_runs_total_amount_nonnegative" CHECK ("total_amount" >= 0),
  "payment_line_reference" text,
  "status" text NOT NULL,
  CONSTRAINT "uq_social_security_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "receivables"."receivable_applications" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "receivable_item_id" uuid NOT NULL,
  "transaction_id" uuid NOT NULL,
  "applied_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_receivable_applications_applied_amount_positive" CHECK ("applied_amount" > 0),
  "applied_at" timestamptz NOT NULL,
  "applied_by" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_receivable_applications_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "payables"."payable_applications" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "payable_item_id" uuid NOT NULL,
  "transaction_id" uuid NOT NULL,
  "applied_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_payable_applications_applied_amount_positive" CHECK ("applied_amount" > 0),
  "applied_at" timestamptz NOT NULL,
  "applied_by" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_payable_applications_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "inventory"."inventory_cost_layers" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "item_id" uuid NOT NULL,
  "warehouse_id" uuid NOT NULL,
  "source_transaction_id" uuid NOT NULL,
  "received_quantity" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_inventory_cost_layers_received_quantity_nonnegative" CHECK ("received_quantity" >= 0),
  "remaining_quantity" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_inventory_cost_layers_remaining_quantity_nonnegative" CHECK ("remaining_quantity" >= 0),
  "unit_cost" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_inventory_cost_layers_unit_cost_nonnegative" CHECK ("unit_cost" >= 0),
  "currency_code" char(3) NOT NULL,
  "effective_at" timestamptz NOT NULL,
  CONSTRAINT "uq_inventory_cost_layers_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "assets"."depreciation_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "period_id" uuid NOT NULL,
  "book_or_tax" text NOT NULL,
  "rule_version_id" uuid NOT NULL,
  "run_number" integer NOT NULL,
  CONSTRAINT "ck_depreciation_runs_run_number_positive" CHECK ("run_number" > 0),
  "input_snapshot" jsonb NOT NULL,
  "total_depreciation" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_depreciation_runs_total_depreciation_nonnegative" CHECK ("total_depreciation" >= 0),
  "journal_entry_id" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_depreciation_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "budget"."budget_commitments" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "budget_line_id" uuid NOT NULL,
  "transaction_id" uuid NOT NULL,
  "commitment_reference" text NOT NULL,
  "committed_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_budget_commitments_committed_amount_nonnegative" CHECK ("committed_amount" >= 0),
  "released_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "status" text NOT NULL,
  "approved_by" uuid,
  CONSTRAINT "uq_budget_commitments_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "audit"."audit_findings" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "finding_key" text NOT NULL,
  "source_control_id" uuid,
  "transaction_id" uuid,
  "risk_level" text NOT NULL,
  "root_cause" text NOT NULL,
  "finding_description" text NOT NULL,
  "evidence_refs" jsonb NOT NULL,
  "owner_user_id" uuid,
  "due_at" timestamptz,
  "status" text NOT NULL,
  "closed_by" uuid,
  CONSTRAINT "uq_audit_findings_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "integrations"."sync_cursors" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "connection_id" uuid NOT NULL,
  "resource_key" text NOT NULL,
  "cursor_value" text,
  "last_event_at" timestamptz,
  "last_success_at" timestamptz,
  "status" text NOT NULL,
  CONSTRAINT "uq_sync_cursors_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "reporting"."report_schedules" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "report_type" text NOT NULL,
  "schedule_expression" text NOT NULL,
  "recipient_scope" jsonb NOT NULL,
  "parameters" jsonb NOT NULL,
  "enabled" boolean NOT NULL DEFAULT true,
  "last_run_at" timestamptz,
  "next_run_at" timestamptz,
  CONSTRAINT "uq_report_schedules_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "governance"."module_contract_tests" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "module_contract_id" uuid NOT NULL,
  "test_id" text NOT NULL,
  "test_type" text NOT NULL,
  "preconditions" jsonb NOT NULL,
  "action" jsonb NOT NULL,
  "expected_result" jsonb NOT NULL,
  "last_result" text,
  "last_run_at" timestamptz,
  CONSTRAINT "uq_module_contract_tests_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "operations"."transaction_lines" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "transaction_id" uuid NOT NULL,
  "line_number" integer NOT NULL,
  CONSTRAINT "ck_transaction_lines_line_number_positive" CHECK ("line_number" > 0),
  "item_id" uuid,
  "description" text NOT NULL,
  "quantity" numeric(20,6),
  CONSTRAINT "ck_transaction_lines_quantity_positive" CHECK ("quantity" > 0),
  "unit_of_measure" text,
  "unit_price" numeric(20,6),
  CONSTRAINT "ck_transaction_lines_unit_price_nonnegative" CHECK ("unit_price" >= 0),
  "discount_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "net_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_transaction_lines_net_amount_nonnegative" CHECK ("net_amount" >= 0),
  "tax_code" text,
  "tax_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "gross_amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_transaction_lines_gross_amount_nonnegative" CHECK ("gross_amount" >= 0),
  "dimensions" jsonb NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT "uq_transaction_lines_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "sales"."sales_document_lines" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "sales_document_id" uuid NOT NULL,
  "line_number" integer NOT NULL,
  CONSTRAINT "ck_sales_document_lines_line_number_positive" CHECK ("line_number" > 0),
  "item_id" uuid,
  "description" text NOT NULL,
  "quantity" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_sales_document_lines_quantity_positive" CHECK ("quantity" > 0),
  "unit_of_measure" text NOT NULL,
  "unit_price" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_sales_document_lines_unit_price_nonnegative" CHECK ("unit_price" >= 0),
  "discount_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "tax_code" text,
  "tax_amount" numeric(20,6) NOT NULL DEFAULT 0,
  "line_total" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_sales_document_lines_line_total_nonnegative" CHECK ("line_total" >= 0),
  CONSTRAINT "uq_sales_document_lines_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "procurement"."purchase_document_lines" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "purchase_document_id" uuid NOT NULL,
  "line_number" integer NOT NULL,
  CONSTRAINT "ck_purchase_document_lines_line_number_positive" CHECK ("line_number" > 0),
  "item_id" uuid,
  "description" text NOT NULL,
  "ordered_quantity" numeric(20,6),
  "received_quantity" numeric(20,6),
  "invoiced_quantity" numeric(20,6),
  "unit_of_measure" text,
  "unit_price" numeric(20,6),
  "tax_code" text,
  "line_total" numeric(20,6),
  CONSTRAINT "uq_purchase_document_lines_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "config"."fiscal_profiles" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "tax_regime_code" text NOT NULL,
  "economic_activities" jsonb NOT NULL DEFAULT '[]'::jsonb,
  "tax_obligations" jsonb NOT NULL DEFAULT '[]'::jsonb,
  "fiscal_postal_code" varchar(5) NOT NULL,
  "valid_from" date NOT NULL,
  "valid_to" date,
  "source_document_id" uuid,
  "verification_status" text NOT NULL,
  "confirmed_by_participant_id" uuid,
  CONSTRAINT "uq_fiscal_profiles_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "config"."accounting_policies" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "policy_key" text NOT NULL,
  "policy_name" text NOT NULL,
  "accounting_framework" text NOT NULL,
  "policy_definition" jsonb NOT NULL,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "status" text NOT NULL,
  "approved_by" uuid,
  "source_rule_version_id" uuid,
  CONSTRAINT "uq_accounting_policies_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tax"."cfdi_records" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "cfdi_uuid" uuid NOT NULL,
  "cfdi_version" text NOT NULL,
  "document_type" text NOT NULL,
  "issuer_rfc" varchar(13) NOT NULL,
  "receiver_rfc" varchar(13) NOT NULL,
  "issued_at" timestamptz NOT NULL,
  "certified_at" timestamptz,
  "currency_code" char(3) NOT NULL,
  "subtotal" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_cfdi_records_subtotal_nonnegative" CHECK ("subtotal" >= 0),
  "tax_total" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_cfdi_records_tax_total_nonnegative" CHECK ("tax_total" >= 0),
  "total" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_cfdi_records_total_nonnegative" CHECK ("total" >= 0),
  "cfdi_status" text NOT NULL,
  "cancellation_date" timestamptz,
  "related_uuids" jsonb NOT NULL DEFAULT '[]'::jsonb,
  "xml_document_id" uuid,
  "metadata_snapshot" jsonb NOT NULL,
  CONSTRAINT "uq_cfdi_records_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "tax"."authority_notices" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "notice_type" text NOT NULL,
  "authority_reference" text,
  "received_at" timestamptz NOT NULL,
  "deadline_at" timestamptz,
  "document_id" uuid NOT NULL,
  "assigned_to" uuid,
  "response_status" text NOT NULL,
  "response_document_id" uuid,
  "filed_at" timestamptz,
  CONSTRAINT "uq_authority_notices_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "practice"."practice_clients" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "legal_entity_id" uuid NOT NULL,
  "client_code" text NOT NULL,
  "service_status" text NOT NULL,
  "relationship_owner_id" uuid NOT NULL,
  "service_tier" text,
  "onboarded_at" date,
  "offboarded_at" date,
  CONSTRAINT "uq_practice_clients_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "practice"."engagements" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "client_id" uuid NOT NULL,
  "engagement_code" text NOT NULL,
  "service_scope" jsonb NOT NULL,
  "start_date" date NOT NULL,
  "end_date" date,
  "engagement_partner_id" uuid NOT NULL,
  "preparer_id" uuid,
  "reviewer_id" uuid,
  "sla_policy" jsonb NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "uq_engagements_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "practice"."engagement_tasks" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "engagement_id" uuid NOT NULL,
  "task_key" text NOT NULL,
  "period_id" uuid,
  "assigned_to" uuid,
  "reviewer_id" uuid,
  "due_at" timestamptz,
  "status" text NOT NULL,
  "output_refs" jsonb NOT NULL DEFAULT '[]'::jsonb,
  CONSTRAINT "uq_engagement_tasks_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "practice"."fee_schedules" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "engagement_id" uuid NOT NULL,
  "fee_type" text NOT NULL,
  "amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_fee_schedules_amount_nonnegative" CHECK ("amount" >= 0),
  "currency_code" char(3) NOT NULL,
  "billing_frequency" text NOT NULL,
  "effective_from" date NOT NULL,
  "effective_to" date,
  "approved_by" uuid NOT NULL,
  CONSTRAINT "uq_fee_schedules_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "government"."public_programs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "program_code" text NOT NULL,
  "program_name" text NOT NULL,
  "fund_id" uuid,
  "valid_from" date NOT NULL,
  "valid_to" date,
  "status" text NOT NULL,
  CONSTRAINT "uq_public_programs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "government"."public_funds" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "fund_code" text NOT NULL,
  "fund_name" text NOT NULL,
  "funding_origin" text NOT NULL,
  "restrictions" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "valid_from" date NOT NULL,
  "valid_to" date,
  CONSTRAINT "uq_public_funds_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "government"."budget_classifiers" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "classifier_type" text NOT NULL,
  "classifier_code" text NOT NULL,
  "classifier_name" text NOT NULL,
  "parent_code" text,
  "source_rule_version_id" uuid,
  "effective_from" date NOT NULL,
  "effective_to" date,
  CONSTRAINT "uq_budget_classifiers_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "government"."budget_events" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "budget_line_id" uuid NOT NULL,
  "transaction_id" uuid,
  "program_id" uuid,
  "fund_id" uuid,
  "moment" text NOT NULL,
  "event_date" date NOT NULL,
  "amount" numeric(20,6) NOT NULL,
  CONSTRAINT "ck_budget_events_amount_nonnegative" CHECK ("amount" >= 0),
  "source_document_id" uuid,
  "source_rule_version_id" uuid NOT NULL,
  "status" text NOT NULL,
  CONSTRAINT "uq_budget_events_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "government"."public_report_runs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "period_id" uuid NOT NULL,
  "report_type" text NOT NULL,
  "classifier_snapshot" jsonb NOT NULL,
  "ledger_snapshot_id" text NOT NULL,
  "output_document_id" uuid,
  "status" text NOT NULL,
  CONSTRAINT "uq_public_report_runs_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "treasury"."bank_statement_batches" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "bank_account_id" uuid NOT NULL,
  "source_document_id" uuid NOT NULL,
  "statement_period_start" date NOT NULL,
  "statement_period_end" date NOT NULL,
  "opening_balance" numeric(20,6) NOT NULL,
  "closing_balance" numeric(20,6) NOT NULL,
  "currency_code" char(3) NOT NULL,
  "row_count" integer NOT NULL,
  CONSTRAINT "ck_bank_statement_batches_row_count_nonnegative" CHECK ("row_count" >= 0),
  "import_status" text NOT NULL,
  CONSTRAINT "uq_bank_statement_batches_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "treasury"."payment_confirmations" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "legal_entity_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "payment_order_id" uuid NOT NULL,
  "provider_reference" text,
  "confirmation_source" text NOT NULL,
  "confirmed_status" text NOT NULL,
  "confirmed_amount" numeric(20,6),
  "confirmed_at" timestamptz,
  "evidence_document_id" uuid,
  CONSTRAINT "uq_payment_confirmations_organization_id" UNIQUE ("organization_id", "id")
);

CREATE TABLE IF NOT EXISTS "decision"."decision_evidence_refs" (
  "id" uuid NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  "organization_id" uuid NOT NULL,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "decision_case_id" uuid NOT NULL,
  "document_id" uuid,
  "transaction_id" uuid,
  "evidence_role" text NOT NULL,
  "snapshot_hash" text NOT NULL,
  "included_in_snapshot" boolean NOT NULL DEFAULT true,
  CONSTRAINT "uq_decision_evidence_refs_organization_id" UNIQUE ("organization_id", "id")
);

ALTER TABLE "identity"."memberships" ADD CONSTRAINT "fk_memberships_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."memberships" ADD CONSTRAINT "fk_memberships_user_id_users" FOREIGN KEY ("user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tenancy"."legal_entities" ADD CONSTRAINT "fk_legal_entities_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_periods" ADD CONSTRAINT "fk_accounting_periods_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_periods" ADD CONSTRAINT "fk_accounting_periods_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_periods" ADD CONSTRAINT "fk_accounting_periods_closed_by_users" FOREIGN KEY ("closed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "master"."counterparties" ADD CONSTRAINT "fk_counterparties_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "master"."counterparties" ADD CONSTRAINT "fk_counterparties_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participants" ADD CONSTRAINT "fk_participants_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participants" ADD CONSTRAINT "fk_participants_user_id_users" FOREIGN KEY ("user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_profile_versions" ADD CONSTRAINT "fk_participant_profile_versions_organization_id_organiz" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_profile_versions" ADD CONSTRAINT "fk_participant_profile_versions_participant_id_particip" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_profile_versions" ADD CONSTRAINT "fk_participant_profile_versions_source_document_id_docu" FOREIGN KEY ("organization_id", "source_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_profile_versions" ADD CONSTRAINT "fk_participant_profile_versions_confirmed_by_users" FOREIGN KEY ("confirmed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."documents" ADD CONSTRAINT "fk_documents_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."documents" ADD CONSTRAINT "fk_documents_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."documents" ADD CONSTRAINT "fk_documents_uploaded_by_participant_id_participants" FOREIGN KEY ("organization_id", "uploaded_by_participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_extractions" ADD CONSTRAINT "fk_document_extractions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_extractions" ADD CONSTRAINT "fk_document_extractions_document_id_documents" FOREIGN KEY ("organization_id", "document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_extractions" ADD CONSTRAINT "fk_document_extractions_reviewed_by_users" FOREIGN KEY ("reviewed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."form_schemas" ADD CONSTRAINT "fk_form_schemas_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."form_schemas" ADD CONSTRAINT "fk_form_schemas_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."data_requests" ADD CONSTRAINT "fk_data_requests_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."data_requests" ADD CONSTRAINT "fk_data_requests_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."data_requests" ADD CONSTRAINT "fk_data_requests_participant_id_participants" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."data_requests" ADD CONSTRAINT "fk_data_requests_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submissions" ADD CONSTRAINT "fk_submissions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submissions" ADD CONSTRAINT "fk_submissions_form_schema_id_form_schemas" FOREIGN KEY ("organization_id", "form_schema_id") REFERENCES "intake"."form_schemas" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submissions" ADD CONSTRAINT "fk_submissions_participant_id_participants" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submissions" ADD CONSTRAINT "fk_submissions_request_id_data_requests" FOREIGN KEY ("organization_id", "request_id") REFERENCES "intake"."data_requests" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."economic_events" ADD CONSTRAINT "fk_economic_events_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."economic_events" ADD CONSTRAINT "fk_economic_events_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."economic_events" ADD CONSTRAINT "fk_economic_events_counterparty_id_counterparties" FOREIGN KEY ("organization_id", "counterparty_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transactions" ADD CONSTRAINT "fk_transactions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transactions" ADD CONSTRAINT "fk_transactions_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transactions" ADD CONSTRAINT "fk_transactions_economic_event_id_economic_events" FOREIGN KEY ("organization_id", "economic_event_id") REFERENCES "operations"."economic_events" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transactions" ADD CONSTRAINT "fk_transactions_created_by_users" FOREIGN KEY ("created_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_approval_policy_id_approval_policies" FOREIGN KEY ("organization_id", "approval_policy_id") REFERENCES "workflow"."approval_policies" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_initiator_user_id_users" FOREIGN KEY ("initiator_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_preparer_user_id_users" FOREIGN KEY ("preparer_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_cases" ADD CONSTRAINT "fk_workflow_cases_decision_case_id_decision_cases" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."approvals" ADD CONSTRAINT "fk_approvals_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."approvals" ADD CONSTRAINT "fk_approvals_workflow_case_id_workflow_cases" FOREIGN KEY ("organization_id", "workflow_case_id") REFERENCES "workflow"."workflow_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."approvals" ADD CONSTRAINT "fk_approvals_approver_user_id_users" FOREIGN KEY ("approver_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."rule_versions" ADD CONSTRAINT "fk_rule_versions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."rule_versions" ADD CONSTRAINT "fk_rule_versions_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."validation_runs" ADD CONSTRAINT "fk_validation_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."validation_runs" ADD CONSTRAINT "fk_validation_runs_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."validation_runs" ADD CONSTRAINT "fk_validation_runs_rule_version_id_rule_versions" FOREIGN KEY ("organization_id", "rule_version_id") REFERENCES "controls"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."exceptions" ADD CONSTRAINT "fk_exceptions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."exceptions" ADD CONSTRAINT "fk_exceptions_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."exceptions" ADD CONSTRAINT "fk_exceptions_validation_run_id_validation_runs" FOREIGN KEY ("organization_id", "validation_run_id") REFERENCES "controls"."validation_runs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."exceptions" ADD CONSTRAINT "fk_exceptions_assigned_to_users" FOREIGN KEY ("assigned_to") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."exceptions" ADD CONSTRAINT "fk_exceptions_verified_by_users" FOREIGN KEY ("verified_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."chart_accounts" ADD CONSTRAINT "fk_chart_accounts_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."chart_accounts" ADD CONSTRAINT "fk_chart_accounts_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."chart_accounts" ADD CONSTRAINT "fk_chart_accounts_parent_account_id_chart_accounts" FOREIGN KEY ("organization_id", "parent_account_id") REFERENCES "accounting"."chart_accounts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_posted_by_users" FOREIGN KEY ("posted_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_decision_case_id_decision_cases" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_entries" ADD CONSTRAINT "fk_journal_entries_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_lines" ADD CONSTRAINT "fk_journal_lines_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_lines" ADD CONSTRAINT "fk_journal_lines_journal_entry_id_journal_entries" FOREIGN KEY ("organization_id", "journal_entry_id") REFERENCES "accounting"."journal_entries" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_lines" ADD CONSTRAINT "fk_journal_lines_account_id_chart_accounts" FOREIGN KEY ("organization_id", "account_id") REFERENCES "accounting"."chart_accounts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_lines" ADD CONSTRAINT "fk_journal_lines_cost_center_id_dimensions" FOREIGN KEY ("organization_id", "cost_center_id") REFERENCES "config"."dimensions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_lines" ADD CONSTRAINT "fk_journal_lines_counterparty_id_counterparties" FOREIGN KEY ("organization_id", "counterparty_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_accounts" ADD CONSTRAINT "fk_bank_accounts_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_accounts" ADD CONSTRAINT "fk_bank_accounts_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_transactions" ADD CONSTRAINT "fk_bank_transactions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_transactions" ADD CONSTRAINT "fk_bank_transactions_bank_account_id_bank_accounts" FOREIGN KEY ("organization_id", "bank_account_id") REFERENCES "treasury"."bank_accounts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."reconciliation_matches" ADD CONSTRAINT "fk_reconciliation_matches_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."reconciliation_matches" ADD CONSTRAINT "fk_reconciliation_matches_bank_transaction_id_bank_tran" FOREIGN KEY ("organization_id", "bank_transaction_id") REFERENCES "treasury"."bank_transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."reconciliation_matches" ADD CONSTRAINT "fk_reconciliation_matches_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."reconciliation_matches" ADD CONSTRAINT "fk_reconciliation_matches_journal_line_id_journal_lines" FOREIGN KEY ("organization_id", "journal_line_id") REFERENCES "accounting"."journal_lines" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."reconciliation_matches" ADD CONSTRAINT "fk_reconciliation_matches_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "integrations"."inbox_events" ADD CONSTRAINT "fk_inbox_events_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "integrations"."outbox_events" ADD CONSTRAINT "fk_outbox_events_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_events" ADD CONSTRAINT "fk_audit_events_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_calculation_runs" ADD CONSTRAINT "fk_tax_calculation_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_calculation_runs" ADD CONSTRAINT "fk_tax_calculation_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_calculation_runs" ADD CONSTRAINT "fk_tax_calculation_runs_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_calculation_runs" ADD CONSTRAINT "fk_tax_calculation_runs_rule_version_id_rule_versions" FOREIGN KEY ("organization_id", "rule_version_id") REFERENCES "controls"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_calculation_runs" ADD CONSTRAINT "fk_tax_calculation_runs_reviewed_by_users" FOREIGN KEY ("reviewed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_runs" ADD CONSTRAINT "fk_payroll_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_runs" ADD CONSTRAINT "fk_payroll_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_items" ADD CONSTRAINT "fk_payroll_items_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_items" ADD CONSTRAINT "fk_payroll_items_payroll_run_id_payroll_runs" FOREIGN KEY ("organization_id", "payroll_run_id") REFERENCES "payroll"."payroll_runs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_items" ADD CONSTRAINT "fk_payroll_items_employee_counterparty_id_counterpartie" FOREIGN KEY ("organization_id", "employee_counterparty_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."stock_movements" ADD CONSTRAINT "fk_stock_movements_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."stock_movements" ADD CONSTRAINT "fk_stock_movements_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."stock_movements" ADD CONSTRAINT "fk_stock_movements_item_id_items" FOREIGN KEY ("organization_id", "item_id") REFERENCES "inventory"."items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."stock_movements" ADD CONSTRAINT "fk_stock_movements_source_transaction_id_transactions" FOREIGN KEY ("organization_id", "source_transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."fixed_assets" ADD CONSTRAINT "fk_fixed_assets_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."fixed_assets" ADD CONSTRAINT "fk_fixed_assets_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."fixed_assets" ADD CONSTRAINT "fk_fixed_assets_acquisition_transaction_id_transactions" FOREIGN KEY ("organization_id", "acquisition_transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_lines" ADD CONSTRAINT "fk_budget_lines_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_lines" ADD CONSTRAINT "fk_budget_lines_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_lines" ADD CONSTRAINT "fk_budget_lines_budget_id_budgets" FOREIGN KEY ("organization_id", "budget_id") REFERENCES "budget"."budgets" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_lines" ADD CONSTRAINT "fk_budget_lines_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_source_transaction_id_transactions" FOREIGN KEY ("organization_id", "source_transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_source_exception_id_exceptions" FOREIGN KEY ("organization_id", "source_exception_id") REFERENCES "controls"."exceptions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_decision_owner_id_users" FOREIGN KEY ("decision_owner_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_cases" ADD CONSTRAINT "fk_decision_cases_decided_by_users" FOREIGN KEY ("decided_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_events" ADD CONSTRAINT "fk_decision_events_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_events" ADD CONSTRAINT "fk_decision_events_decision_case_id_decision_cases" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_events" ADD CONSTRAINT "fk_decision_events_actor_id_users" FOREIGN KEY ("actor_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_approvals" ADD CONSTRAINT "fk_decision_approvals_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_approvals" ADD CONSTRAINT "fk_decision_approvals_decision_case_id_decision_cases" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_approvals" ADD CONSTRAINT "fk_decision_approvals_approver_id_users" FOREIGN KEY ("approver_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."authority_sources" ADD CONSTRAINT "fk_authority_sources_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."authority_sources" ADD CONSTRAINT "fk_authority_sources_verified_by_users" FOREIGN KEY ("verified_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_definitions" ADD CONSTRAINT "fk_rule_definitions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_versions" ADD CONSTRAINT "fk_rule_versions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_versions" ADD CONSTRAINT "fk_rule_versions_rule_definition_id_rule_definitions" FOREIGN KEY ("organization_id", "rule_definition_id") REFERENCES "governance"."rule_definitions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_versions" ADD CONSTRAINT "fk_rule_versions_source_id_authority_sources" FOREIGN KEY ("organization_id", "source_id") REFERENCES "governance"."authority_sources" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_versions" ADD CONSTRAINT "fk_rule_versions_approved_by_domain_users" FOREIGN KEY ("approved_by_domain") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_versions" ADD CONSTRAINT "fk_rule_versions_approved_by_legal_users" FOREIGN KEY ("approved_by_legal") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."rule_versions" ADD CONSTRAINT "fk_rule_versions_approved_by_engineering_users" FOREIGN KEY ("approved_by_engineering") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."regulatory_change_cases" ADD CONSTRAINT "fk_regulatory_change_cases_organization_id_organization" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."regulatory_change_cases" ADD CONSTRAINT "fk_regulatory_change_cases_source_id_authority_sources" FOREIGN KEY ("organization_id", "source_id") REFERENCES "governance"."authority_sources" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."regulatory_change_cases" ADD CONSTRAINT "fk_regulatory_change_cases_assigned_to_users" FOREIGN KEY ("assigned_to") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."participant_data_owners" ADD CONSTRAINT "fk_participant_data_owners_organization_id_organization" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."participant_data_owners" ADD CONSTRAINT "fk_participant_data_owners_participant_id_participants" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."participant_data_owners" ADD CONSTRAINT "fk_participant_data_owners_owner_user_id_users" FOREIGN KEY ("owner_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submission_answers" ADD CONSTRAINT "fk_submission_answers_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submission_answers" ADD CONSTRAINT "fk_submission_answers_submission_id_submissions" FOREIGN KEY ("organization_id", "submission_id") REFERENCES "intake"."submissions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submission_answers" ADD CONSTRAINT "fk_submission_answers_source_document_id_documents" FOREIGN KEY ("organization_id", "source_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submission_answers" ADD CONSTRAINT "fk_submission_answers_extraction_id_document_extraction" FOREIGN KEY ("organization_id", "extraction_id") REFERENCES "documents"."document_extractions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."submission_answers" ADD CONSTRAINT "fk_submission_answers_confirmed_by_users" FOREIGN KEY ("confirmed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."missing_requirements" ADD CONSTRAINT "fk_missing_requirements_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."missing_requirements" ADD CONSTRAINT "fk_missing_requirements_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."missing_requirements" ADD CONSTRAINT "fk_missing_requirements_owner_participant_id_participan" FOREIGN KEY ("organization_id", "owner_participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."missing_requirements" ADD CONSTRAINT "fk_missing_requirements_owner_user_id_users" FOREIGN KEY ("owner_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."missing_requirements" ADD CONSTRAINT "fk_missing_requirements_resolution_evidence_id_document" FOREIGN KEY ("organization_id", "resolution_evidence_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_relations" ADD CONSTRAINT "fk_document_relations_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_relations" ADD CONSTRAINT "fk_document_relations_source_document_id_documents" FOREIGN KEY ("organization_id", "source_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_relations" ADD CONSTRAINT "fk_document_relations_target_document_id_documents" FOREIGN KEY ("organization_id", "target_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_relations" ADD CONSTRAINT "fk_document_relations_created_by_users" FOREIGN KEY ("created_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_storage_objects" ADD CONSTRAINT "fk_document_storage_objects_organization_id_organizatio" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "documents"."document_storage_objects" ADD CONSTRAINT "fk_document_storage_objects_document_id_documents" FOREIGN KEY ("organization_id", "document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_tasks" ADD CONSTRAINT "fk_workflow_tasks_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_tasks" ADD CONSTRAINT "fk_workflow_tasks_workflow_case_id_workflow_cases" FOREIGN KEY ("organization_id", "workflow_case_id") REFERENCES "workflow"."workflow_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."workflow_tasks" ADD CONSTRAINT "fk_workflow_tasks_assignee_user_id_users" FOREIGN KEY ("assignee_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."approval_policies" ADD CONSTRAINT "fk_approval_policies_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "workflow"."approval_policies" ADD CONSTRAINT "fk_approval_policies_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."control_definitions" ADD CONSTRAINT "fk_control_definitions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."corrective_actions" ADD CONSTRAINT "fk_corrective_actions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."corrective_actions" ADD CONSTRAINT "fk_corrective_actions_exception_id_exceptions" FOREIGN KEY ("organization_id", "exception_id") REFERENCES "controls"."exceptions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."corrective_actions" ADD CONSTRAINT "fk_corrective_actions_assigned_to_users" FOREIGN KEY ("assigned_to") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."corrective_actions" ADD CONSTRAINT "fk_corrective_actions_verified_by_users" FOREIGN KEY ("verified_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."subledger_balances" ADD CONSTRAINT "fk_subledger_balances_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."subledger_balances" ADD CONSTRAINT "fk_subledger_balances_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."subledger_balances" ADD CONSTRAINT "fk_subledger_balances_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."subledger_balances" ADD CONSTRAINT "fk_subledger_balances_control_account_id_chart_accounts" FOREIGN KEY ("organization_id", "control_account_id") REFERENCES "accounting"."chart_accounts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_reversals" ADD CONSTRAINT "fk_journal_reversals_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_reversals" ADD CONSTRAINT "fk_journal_reversals_original_entry_id_journal_entries" FOREIGN KEY ("organization_id", "original_entry_id") REFERENCES "accounting"."journal_entries" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_reversals" ADD CONSTRAINT "fk_journal_reversals_reversal_entry_id_journal_entries" FOREIGN KEY ("organization_id", "reversal_entry_id") REFERENCES "accounting"."journal_entries" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "accounting"."journal_reversals" ADD CONSTRAINT "fk_journal_reversals_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_documents" ADD CONSTRAINT "fk_sales_documents_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_documents" ADD CONSTRAINT "fk_sales_documents_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_documents" ADD CONSTRAINT "fk_sales_documents_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_documents" ADD CONSTRAINT "fk_sales_documents_customer_id_counterparties" FOREIGN KEY ("organization_id", "customer_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_documents" ADD CONSTRAINT "fk_purchase_documents_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_documents" ADD CONSTRAINT "fk_purchase_documents_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_documents" ADD CONSTRAINT "fk_purchase_documents_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_documents" ADD CONSTRAINT "fk_purchase_documents_supplier_id_counterparties" FOREIGN KEY ("organization_id", "supplier_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "expenses"."expense_reports" ADD CONSTRAINT "fk_expense_reports_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "expenses"."expense_reports" ADD CONSTRAINT "fk_expense_reports_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "expenses"."expense_reports" ADD CONSTRAINT "fk_expense_reports_participant_id_participants" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "expenses"."expense_reports" ADD CONSTRAINT "fk_expense_reports_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_items" ADD CONSTRAINT "fk_receivable_items_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_items" ADD CONSTRAINT "fk_receivable_items_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_items" ADD CONSTRAINT "fk_receivable_items_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_items" ADD CONSTRAINT "fk_receivable_items_customer_id_counterparties" FOREIGN KEY ("organization_id", "customer_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_items" ADD CONSTRAINT "fk_receivable_items_document_id_documents" FOREIGN KEY ("organization_id", "document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_items" ADD CONSTRAINT "fk_payable_items_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_items" ADD CONSTRAINT "fk_payable_items_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_items" ADD CONSTRAINT "fk_payable_items_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_items" ADD CONSTRAINT "fk_payable_items_supplier_id_counterparties" FOREIGN KEY ("organization_id", "supplier_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_items" ADD CONSTRAINT "fk_payable_items_document_id_documents" FOREIGN KEY ("organization_id", "document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_orders" ADD CONSTRAINT "fk_payment_orders_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_orders" ADD CONSTRAINT "fk_payment_orders_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_orders" ADD CONSTRAINT "fk_payment_orders_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_orders" ADD CONSTRAINT "fk_payment_orders_bank_account_id_bank_accounts" FOREIGN KEY ("organization_id", "bank_account_id") REFERENCES "treasury"."bank_accounts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_orders" ADD CONSTRAINT "fk_payment_orders_beneficiary_counterparty_id_counterpa" FOREIGN KEY ("organization_id", "beneficiary_counterparty_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."employees" ADD CONSTRAINT "fk_employees_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."employees" ADD CONSTRAINT "fk_employees_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."employees" ADD CONSTRAINT "fk_employees_counterparty_id_counterparties" FOREIGN KEY ("organization_id", "counterparty_id") REFERENCES "master"."counterparties" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_incidents" ADD CONSTRAINT "fk_payroll_incidents_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_incidents" ADD CONSTRAINT "fk_payroll_incidents_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_incidents" ADD CONSTRAINT "fk_payroll_incidents_employee_id_employees" FOREIGN KEY ("organization_id", "employee_id") REFERENCES "payroll"."employees" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_incidents" ADD CONSTRAINT "fk_payroll_incidents_evidence_document_id_documents" FOREIGN KEY ("organization_id", "evidence_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."payroll_incidents" ADD CONSTRAINT "fk_payroll_incidents_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."items" ADD CONSTRAINT "fk_items_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."items" ADD CONSTRAINT "fk_items_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."warehouses" ADD CONSTRAINT "fk_warehouses_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."warehouses" ADD CONSTRAINT "fk_warehouses_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budgets" ADD CONSTRAINT "fk_budgets_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budgets" ADD CONSTRAINT "fk_budgets_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budgets" ADD CONSTRAINT "fk_budgets_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."dimensions" ADD CONSTRAINT "fk_dimensions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."dimensions" ADD CONSTRAINT "fk_dimensions_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."dimensions" ADD CONSTRAINT "fk_dimensions_parent_id_dimensions" FOREIGN KEY ("organization_id", "parent_id") REFERENCES "config"."dimensions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."module_configurations" ADD CONSTRAINT "fk_module_configurations_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."module_configurations" ADD CONSTRAINT "fk_module_configurations_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."module_configurations" ADD CONSTRAINT "fk_module_configurations_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_runs" ADD CONSTRAINT "fk_close_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_runs" ADD CONSTRAINT "fk_close_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_runs" ADD CONSTRAINT "fk_close_runs_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_runs" ADD CONSTRAINT "fk_close_runs_started_by_users" FOREIGN KEY ("started_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_runs" ADD CONSTRAINT "fk_close_runs_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_checklist_items" ADD CONSTRAINT "fk_close_checklist_items_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "close"."close_checklist_items" ADD CONSTRAINT "fk_close_checklist_items_close_run_id_close_runs" FOREIGN KEY ("organization_id", "close_run_id") REFERENCES "close"."close_runs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_runs" ADD CONSTRAINT "fk_report_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_runs" ADD CONSTRAINT "fk_report_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_runs" ADD CONSTRAINT "fk_report_runs_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_runs" ADD CONSTRAINT "fk_report_runs_output_document_id_documents" FOREIGN KEY ("organization_id", "output_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_runs" ADD CONSTRAINT "fk_report_runs_generated_by_users" FOREIGN KEY ("generated_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "integrations"."external_connections" ADD CONSTRAINT "fk_external_connections_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."module_contracts" ADD CONSTRAINT "fk_module_contracts_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."module_contracts" ADD CONSTRAINT "fk_module_contracts_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."participant_consents" ADD CONSTRAINT "fk_participant_consents_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."participant_consents" ADD CONSTRAINT "fk_participant_consents_participant_id_participants" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "intake"."participant_consents" ADD CONSTRAINT "fk_participant_consents_proof_document_id_documents" FOREIGN KEY ("organization_id", "proof_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_roles" ADD CONSTRAINT "fk_participant_roles_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_roles" ADD CONSTRAINT "fk_participant_roles_participant_id_participants" FOREIGN KEY ("organization_id", "participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "identity"."participant_roles" ADD CONSTRAINT "fk_participant_roles_granted_by_users" FOREIGN KEY ("granted_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_comments" ADD CONSTRAINT "fk_decision_comments_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_comments" ADD CONSTRAINT "fk_decision_comments_decision_case_id_decision_cases" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_comments" ADD CONSTRAINT "fk_decision_comments_author_id_users" FOREIGN KEY ("author_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "controls"."checkpoint_definitions" ADD CONSTRAINT "fk_checkpoint_definitions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."decision_audit_snapshots" ADD CONSTRAINT "fk_decision_audit_snapshots_organization_id_organizatio" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."decision_audit_snapshots" ADD CONSTRAINT "fk_decision_audit_snapshots_decision_case_id_decision_c" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."decision_audit_snapshots" ADD CONSTRAINT "fk_decision_audit_snapshots_created_for_user_id_users" FOREIGN KEY ("created_for_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_period_obligations" ADD CONSTRAINT "fk_tax_period_obligations_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_period_obligations" ADD CONSTRAINT "fk_tax_period_obligations_legal_entity_id_legal_entitie" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_period_obligations" ADD CONSTRAINT "fk_tax_period_obligations_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_period_obligations" ADD CONSTRAINT "fk_tax_period_obligations_source_rule_version_id_rule_v" FOREIGN KEY ("organization_id", "source_rule_version_id") REFERENCES "governance"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_period_obligations" ADD CONSTRAINT "fk_tax_period_obligations_responsible_user_id_users" FOREIGN KEY ("responsible_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_period_obligations" ADD CONSTRAINT "fk_tax_period_obligations_acknowledgment_document_id_do" FOREIGN KEY ("organization_id", "acknowledgment_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_workpapers" ADD CONSTRAINT "fk_tax_workpapers_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_workpapers" ADD CONSTRAINT "fk_tax_workpapers_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_workpapers" ADD CONSTRAINT "fk_tax_workpapers_calculation_run_id_tax_calculation_ru" FOREIGN KEY ("organization_id", "calculation_run_id") REFERENCES "tax"."tax_calculation_runs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_workpapers" ADD CONSTRAINT "fk_tax_workpapers_reviewed_by_users" FOREIGN KEY ("reviewed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_return_submissions" ADD CONSTRAINT "fk_tax_return_submissions_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_return_submissions" ADD CONSTRAINT "fk_tax_return_submissions_legal_entity_id_legal_entitie" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_return_submissions" ADD CONSTRAINT "fk_tax_return_submissions_obligation_id_tax_period_obli" FOREIGN KEY ("organization_id", "obligation_id") REFERENCES "tax"."tax_period_obligations" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_return_submissions" ADD CONSTRAINT "fk_tax_return_submissions_calculation_run_id_tax_calcul" FOREIGN KEY ("organization_id", "calculation_run_id") REFERENCES "tax"."tax_calculation_runs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_return_submissions" ADD CONSTRAINT "fk_tax_return_submissions_acknowledgment_document_id_do" FOREIGN KEY ("organization_id", "acknowledgment_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."tax_return_submissions" ADD CONSTRAINT "fk_tax_return_submissions_authorized_by_users" FOREIGN KEY ("authorized_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."social_security_runs" ADD CONSTRAINT "fk_social_security_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."social_security_runs" ADD CONSTRAINT "fk_social_security_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payroll"."social_security_runs" ADD CONSTRAINT "fk_social_security_runs_payroll_run_id_payroll_runs" FOREIGN KEY ("organization_id", "payroll_run_id") REFERENCES "payroll"."payroll_runs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_applications" ADD CONSTRAINT "fk_receivable_applications_organization_id_organization" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_applications" ADD CONSTRAINT "fk_receivable_applications_legal_entity_id_legal_entiti" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_applications" ADD CONSTRAINT "fk_receivable_applications_receivable_item_id_receivabl" FOREIGN KEY ("organization_id", "receivable_item_id") REFERENCES "receivables"."receivable_items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_applications" ADD CONSTRAINT "fk_receivable_applications_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "receivables"."receivable_applications" ADD CONSTRAINT "fk_receivable_applications_applied_by_users" FOREIGN KEY ("applied_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_applications" ADD CONSTRAINT "fk_payable_applications_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_applications" ADD CONSTRAINT "fk_payable_applications_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_applications" ADD CONSTRAINT "fk_payable_applications_payable_item_id_payable_items" FOREIGN KEY ("organization_id", "payable_item_id") REFERENCES "payables"."payable_items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_applications" ADD CONSTRAINT "fk_payable_applications_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "payables"."payable_applications" ADD CONSTRAINT "fk_payable_applications_applied_by_users" FOREIGN KEY ("applied_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."inventory_cost_layers" ADD CONSTRAINT "fk_inventory_cost_layers_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."inventory_cost_layers" ADD CONSTRAINT "fk_inventory_cost_layers_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."inventory_cost_layers" ADD CONSTRAINT "fk_inventory_cost_layers_item_id_items" FOREIGN KEY ("organization_id", "item_id") REFERENCES "inventory"."items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."inventory_cost_layers" ADD CONSTRAINT "fk_inventory_cost_layers_warehouse_id_warehouses" FOREIGN KEY ("organization_id", "warehouse_id") REFERENCES "inventory"."warehouses" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "inventory"."inventory_cost_layers" ADD CONSTRAINT "fk_inventory_cost_layers_source_transaction_id_transact" FOREIGN KEY ("organization_id", "source_transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."depreciation_runs" ADD CONSTRAINT "fk_depreciation_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."depreciation_runs" ADD CONSTRAINT "fk_depreciation_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."depreciation_runs" ADD CONSTRAINT "fk_depreciation_runs_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."depreciation_runs" ADD CONSTRAINT "fk_depreciation_runs_rule_version_id_rule_versions" FOREIGN KEY ("organization_id", "rule_version_id") REFERENCES "governance"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "assets"."depreciation_runs" ADD CONSTRAINT "fk_depreciation_runs_journal_entry_id_journal_entries" FOREIGN KEY ("organization_id", "journal_entry_id") REFERENCES "accounting"."journal_entries" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_commitments" ADD CONSTRAINT "fk_budget_commitments_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_commitments" ADD CONSTRAINT "fk_budget_commitments_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_commitments" ADD CONSTRAINT "fk_budget_commitments_budget_line_id_budget_lines" FOREIGN KEY ("organization_id", "budget_line_id") REFERENCES "budget"."budget_lines" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_commitments" ADD CONSTRAINT "fk_budget_commitments_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "budget"."budget_commitments" ADD CONSTRAINT "fk_budget_commitments_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_findings" ADD CONSTRAINT "fk_audit_findings_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_findings" ADD CONSTRAINT "fk_audit_findings_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_findings" ADD CONSTRAINT "fk_audit_findings_source_control_id_control_definitions" FOREIGN KEY ("organization_id", "source_control_id") REFERENCES "controls"."control_definitions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_findings" ADD CONSTRAINT "fk_audit_findings_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_findings" ADD CONSTRAINT "fk_audit_findings_owner_user_id_users" FOREIGN KEY ("owner_user_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "audit"."audit_findings" ADD CONSTRAINT "fk_audit_findings_closed_by_users" FOREIGN KEY ("closed_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "integrations"."sync_cursors" ADD CONSTRAINT "fk_sync_cursors_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "integrations"."sync_cursors" ADD CONSTRAINT "fk_sync_cursors_connection_id_external_connections" FOREIGN KEY ("organization_id", "connection_id") REFERENCES "integrations"."external_connections" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_schedules" ADD CONSTRAINT "fk_report_schedules_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "reporting"."report_schedules" ADD CONSTRAINT "fk_report_schedules_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."module_contract_tests" ADD CONSTRAINT "fk_module_contract_tests_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "governance"."module_contract_tests" ADD CONSTRAINT "fk_module_contract_tests_module_contract_id_module_cont" FOREIGN KEY ("organization_id", "module_contract_id") REFERENCES "governance"."module_contracts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transaction_lines" ADD CONSTRAINT "fk_transaction_lines_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transaction_lines" ADD CONSTRAINT "fk_transaction_lines_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transaction_lines" ADD CONSTRAINT "fk_transaction_lines_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "operations"."transaction_lines" ADD CONSTRAINT "fk_transaction_lines_item_id_items" FOREIGN KEY ("organization_id", "item_id") REFERENCES "inventory"."items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_document_lines" ADD CONSTRAINT "fk_sales_document_lines_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_document_lines" ADD CONSTRAINT "fk_sales_document_lines_sales_document_id_sales_documen" FOREIGN KEY ("organization_id", "sales_document_id") REFERENCES "sales"."sales_documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "sales"."sales_document_lines" ADD CONSTRAINT "fk_sales_document_lines_item_id_items" FOREIGN KEY ("organization_id", "item_id") REFERENCES "inventory"."items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_document_lines" ADD CONSTRAINT "fk_purchase_document_lines_organization_id_organization" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_document_lines" ADD CONSTRAINT "fk_purchase_document_lines_purchase_document_id_purchas" FOREIGN KEY ("organization_id", "purchase_document_id") REFERENCES "procurement"."purchase_documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "procurement"."purchase_document_lines" ADD CONSTRAINT "fk_purchase_document_lines_item_id_items" FOREIGN KEY ("organization_id", "item_id") REFERENCES "inventory"."items" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."fiscal_profiles" ADD CONSTRAINT "fk_fiscal_profiles_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."fiscal_profiles" ADD CONSTRAINT "fk_fiscal_profiles_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."fiscal_profiles" ADD CONSTRAINT "fk_fiscal_profiles_source_document_id_documents" FOREIGN KEY ("organization_id", "source_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."fiscal_profiles" ADD CONSTRAINT "fk_fiscal_profiles_confirmed_by_participant_id_particip" FOREIGN KEY ("organization_id", "confirmed_by_participant_id") REFERENCES "identity"."participants" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_policies" ADD CONSTRAINT "fk_accounting_policies_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_policies" ADD CONSTRAINT "fk_accounting_policies_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_policies" ADD CONSTRAINT "fk_accounting_policies_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "config"."accounting_policies" ADD CONSTRAINT "fk_accounting_policies_source_rule_version_id_rule_vers" FOREIGN KEY ("organization_id", "source_rule_version_id") REFERENCES "governance"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."cfdi_records" ADD CONSTRAINT "fk_cfdi_records_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."cfdi_records" ADD CONSTRAINT "fk_cfdi_records_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."cfdi_records" ADD CONSTRAINT "fk_cfdi_records_xml_document_id_documents" FOREIGN KEY ("organization_id", "xml_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."authority_notices" ADD CONSTRAINT "fk_authority_notices_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."authority_notices" ADD CONSTRAINT "fk_authority_notices_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."authority_notices" ADD CONSTRAINT "fk_authority_notices_document_id_documents" FOREIGN KEY ("organization_id", "document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."authority_notices" ADD CONSTRAINT "fk_authority_notices_assigned_to_users" FOREIGN KEY ("assigned_to") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "tax"."authority_notices" ADD CONSTRAINT "fk_authority_notices_response_document_id_documents" FOREIGN KEY ("organization_id", "response_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."practice_clients" ADD CONSTRAINT "fk_practice_clients_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."practice_clients" ADD CONSTRAINT "fk_practice_clients_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."practice_clients" ADD CONSTRAINT "fk_practice_clients_relationship_owner_id_users" FOREIGN KEY ("relationship_owner_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagements" ADD CONSTRAINT "fk_engagements_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagements" ADD CONSTRAINT "fk_engagements_client_id_practice_clients" FOREIGN KEY ("organization_id", "client_id") REFERENCES "practice"."practice_clients" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagements" ADD CONSTRAINT "fk_engagements_engagement_partner_id_users" FOREIGN KEY ("engagement_partner_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagements" ADD CONSTRAINT "fk_engagements_preparer_id_users" FOREIGN KEY ("preparer_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagements" ADD CONSTRAINT "fk_engagements_reviewer_id_users" FOREIGN KEY ("reviewer_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagement_tasks" ADD CONSTRAINT "fk_engagement_tasks_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagement_tasks" ADD CONSTRAINT "fk_engagement_tasks_engagement_id_engagements" FOREIGN KEY ("organization_id", "engagement_id") REFERENCES "practice"."engagements" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagement_tasks" ADD CONSTRAINT "fk_engagement_tasks_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagement_tasks" ADD CONSTRAINT "fk_engagement_tasks_assigned_to_users" FOREIGN KEY ("assigned_to") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."engagement_tasks" ADD CONSTRAINT "fk_engagement_tasks_reviewer_id_users" FOREIGN KEY ("reviewer_id") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."fee_schedules" ADD CONSTRAINT "fk_fee_schedules_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."fee_schedules" ADD CONSTRAINT "fk_fee_schedules_engagement_id_engagements" FOREIGN KEY ("organization_id", "engagement_id") REFERENCES "practice"."engagements" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "practice"."fee_schedules" ADD CONSTRAINT "fk_fee_schedules_approved_by_users" FOREIGN KEY ("approved_by") REFERENCES "identity"."users" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_programs" ADD CONSTRAINT "fk_public_programs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_programs" ADD CONSTRAINT "fk_public_programs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_programs" ADD CONSTRAINT "fk_public_programs_fund_id_public_funds" FOREIGN KEY ("organization_id", "fund_id") REFERENCES "government"."public_funds" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_funds" ADD CONSTRAINT "fk_public_funds_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_funds" ADD CONSTRAINT "fk_public_funds_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_classifiers" ADD CONSTRAINT "fk_budget_classifiers_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_classifiers" ADD CONSTRAINT "fk_budget_classifiers_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_classifiers" ADD CONSTRAINT "fk_budget_classifiers_source_rule_version_id_rule_versi" FOREIGN KEY ("organization_id", "source_rule_version_id") REFERENCES "governance"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_budget_line_id_budget_lines" FOREIGN KEY ("organization_id", "budget_line_id") REFERENCES "budget"."budget_lines" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_program_id_public_programs" FOREIGN KEY ("organization_id", "program_id") REFERENCES "government"."public_programs" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_fund_id_public_funds" FOREIGN KEY ("organization_id", "fund_id") REFERENCES "government"."public_funds" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_source_document_id_documents" FOREIGN KEY ("organization_id", "source_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."budget_events" ADD CONSTRAINT "fk_budget_events_source_rule_version_id_rule_versions" FOREIGN KEY ("organization_id", "source_rule_version_id") REFERENCES "governance"."rule_versions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_report_runs" ADD CONSTRAINT "fk_public_report_runs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_report_runs" ADD CONSTRAINT "fk_public_report_runs_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_report_runs" ADD CONSTRAINT "fk_public_report_runs_period_id_accounting_periods" FOREIGN KEY ("organization_id", "period_id") REFERENCES "config"."accounting_periods" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "government"."public_report_runs" ADD CONSTRAINT "fk_public_report_runs_output_document_id_documents" FOREIGN KEY ("organization_id", "output_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_statement_batches" ADD CONSTRAINT "fk_bank_statement_batches_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_statement_batches" ADD CONSTRAINT "fk_bank_statement_batches_legal_entity_id_legal_entitie" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_statement_batches" ADD CONSTRAINT "fk_bank_statement_batches_bank_account_id_bank_accounts" FOREIGN KEY ("organization_id", "bank_account_id") REFERENCES "treasury"."bank_accounts" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."bank_statement_batches" ADD CONSTRAINT "fk_bank_statement_batches_source_document_id_documents" FOREIGN KEY ("organization_id", "source_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_confirmations" ADD CONSTRAINT "fk_payment_confirmations_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_confirmations" ADD CONSTRAINT "fk_payment_confirmations_legal_entity_id_legal_entities" FOREIGN KEY ("organization_id", "legal_entity_id") REFERENCES "tenancy"."legal_entities" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_confirmations" ADD CONSTRAINT "fk_payment_confirmations_payment_order_id_payment_order" FOREIGN KEY ("organization_id", "payment_order_id") REFERENCES "treasury"."payment_orders" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "treasury"."payment_confirmations" ADD CONSTRAINT "fk_payment_confirmations_evidence_document_id_documents" FOREIGN KEY ("organization_id", "evidence_document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_evidence_refs" ADD CONSTRAINT "fk_decision_evidence_refs_organization_id_organizations" FOREIGN KEY ("organization_id") REFERENCES "tenancy"."organizations" ("id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_evidence_refs" ADD CONSTRAINT "fk_decision_evidence_refs_decision_case_id_decision_cas" FOREIGN KEY ("organization_id", "decision_case_id") REFERENCES "decision"."decision_cases" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_evidence_refs" ADD CONSTRAINT "fk_decision_evidence_refs_document_id_documents" FOREIGN KEY ("organization_id", "document_id") REFERENCES "documents"."documents" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

ALTER TABLE "decision"."decision_evidence_refs" ADD CONSTRAINT "fk_decision_evidence_refs_transaction_id_transactions" FOREIGN KEY ("organization_id", "transaction_id") REFERENCES "operations"."transactions" ("organization_id", "id") DEFERRABLE INITIALLY IMMEDIATE;

CREATE UNIQUE INDEX IF NOT EXISTS "uq_legal_entity_rfc" ON "tenancy"."legal_entities" (organization_id,rfc);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_period_entity_code" ON "config"."accounting_periods" (legal_entity_id,period_code);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_counterparty_rfc" ON "master"."counterparties" (organization_id,counterparty_type,rfc) WHERE rfc IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS "uq_account_entity_code" ON "accounting"."chart_accounts" (legal_entity_id,account_code);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_journal_entity_number" ON "accounting"."journal_entries" (legal_entity_id,entry_number);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_journal_posting_key" ON "accounting"."journal_entries" (organization_id,posting_key) WHERE posting_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS "uq_journal_line_number" ON "accounting"."journal_lines" (journal_entry_id,line_no);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_transaction_idempotency" ON "operations"."transactions" (organization_id,idempotency_key);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_bank_dedupe" ON "treasury"."bank_transactions" (bank_account_id,dedupe_key);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_asset_tag" ON "assets"."fixed_assets" (legal_entity_id,asset_tag);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_employee_number" ON "payroll"."employees" (legal_entity_id,employee_number);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_decision_number" ON "decision"."decision_cases" (legal_entity_id,case_number);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_rule_key" ON "governance"."rule_definitions" (organization_id,rule_key);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_module_contract_version" ON "governance"."module_contracts" (module_key,contract_version);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_module_config_version" ON "config"."module_configurations" (legal_entity_id,module_key,configuration_key,version_number);

CREATE UNIQUE INDEX IF NOT EXISTS "uq_budget_version" ON "budget"."budgets" (legal_entity_id,budget_code,fiscal_year,version_number);

CREATE INDEX IF NOT EXISTS "ix_organizations_status" ON "tenancy"."organizations" ("status");

CREATE INDEX IF NOT EXISTS "ix_users_status" ON "identity"."users" ("status");

CREATE INDEX IF NOT EXISTS "ix_memberships_org_created" ON "identity"."memberships" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_memberships_status" ON "identity"."memberships" ("status");

CREATE INDEX IF NOT EXISTS "ix_legal_entities_org_created" ON "tenancy"."legal_entities" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_legal_entities_status" ON "tenancy"."legal_entities" ("status");

CREATE INDEX IF NOT EXISTS "ix_legal_entities_effective_from" ON "tenancy"."legal_entities" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_accounting_periods_org_created" ON "config"."accounting_periods" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_accounting_periods_status" ON "config"."accounting_periods" ("status");

CREATE INDEX IF NOT EXISTS "ix_accounting_periods_legal_entity_id" ON "config"."accounting_periods" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_counterparties_org_created" ON "master"."counterparties" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_counterparties_status" ON "master"."counterparties" ("status");

CREATE INDEX IF NOT EXISTS "ix_counterparties_legal_entity_id" ON "master"."counterparties" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_participants_org_created" ON "identity"."participants" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_participants_status" ON "identity"."participants" ("status");

CREATE INDEX IF NOT EXISTS "ix_participant_profile_versions_org_created" ON "identity"."participant_profile_versions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_participant_profile_versions_participant_id" ON "identity"."participant_profile_versions" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_participant_profile_versions_effective_from" ON "identity"."participant_profile_versions" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_documents_org_created" ON "documents"."documents" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_documents_status" ON "documents"."documents" ("status");

CREATE INDEX IF NOT EXISTS "ix_documents_legal_entity_id" ON "documents"."documents" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_document_extractions_org_created" ON "documents"."document_extractions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_form_schemas_org_created" ON "intake"."form_schemas" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_form_schemas_status" ON "intake"."form_schemas" ("status");

CREATE INDEX IF NOT EXISTS "ix_form_schemas_effective_from" ON "intake"."form_schemas" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_data_requests_org_created" ON "intake"."data_requests" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_data_requests_status" ON "intake"."data_requests" ("status");

CREATE INDEX IF NOT EXISTS "ix_data_requests_legal_entity_id" ON "intake"."data_requests" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_data_requests_transaction_id" ON "intake"."data_requests" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_data_requests_participant_id" ON "intake"."data_requests" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_data_requests_due_at" ON "intake"."data_requests" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_submissions_org_created" ON "intake"."submissions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_submissions_status" ON "intake"."submissions" ("status");

CREATE INDEX IF NOT EXISTS "ix_submissions_participant_id" ON "intake"."submissions" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_economic_events_org_created" ON "operations"."economic_events" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_economic_events_status" ON "operations"."economic_events" ("status");

CREATE INDEX IF NOT EXISTS "ix_economic_events_legal_entity_id" ON "operations"."economic_events" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_transactions_org_created" ON "operations"."transactions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_transactions_status" ON "operations"."transactions" ("status");

CREATE INDEX IF NOT EXISTS "ix_transactions_legal_entity_id" ON "operations"."transactions" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_workflow_cases_org_created" ON "workflow"."workflow_cases" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_workflow_cases_legal_entity_id" ON "workflow"."workflow_cases" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_workflow_cases_transaction_id" ON "workflow"."workflow_cases" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_approvals_org_created" ON "workflow"."approvals" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_rule_versions_org_created" ON "controls"."rule_versions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_rule_versions_status" ON "controls"."rule_versions" ("status");

CREATE INDEX IF NOT EXISTS "ix_rule_versions_effective_from" ON "controls"."rule_versions" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_validation_runs_org_created" ON "controls"."validation_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_validation_runs_status" ON "controls"."validation_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_validation_runs_transaction_id" ON "controls"."validation_runs" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_exceptions_org_created" ON "controls"."exceptions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_exceptions_status" ON "controls"."exceptions" ("status");

CREATE INDEX IF NOT EXISTS "ix_exceptions_transaction_id" ON "controls"."exceptions" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_chart_accounts_org_created" ON "accounting"."chart_accounts" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_chart_accounts_legal_entity_id" ON "accounting"."chart_accounts" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_chart_accounts_effective_from" ON "accounting"."chart_accounts" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_journal_entries_org_created" ON "accounting"."journal_entries" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_journal_entries_status" ON "accounting"."journal_entries" ("status");

CREATE INDEX IF NOT EXISTS "ix_journal_entries_legal_entity_id" ON "accounting"."journal_entries" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_journal_entries_period_id" ON "accounting"."journal_entries" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_journal_entries_transaction_id" ON "accounting"."journal_entries" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_journal_lines_org_created" ON "accounting"."journal_lines" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_bank_accounts_org_created" ON "treasury"."bank_accounts" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_bank_accounts_legal_entity_id" ON "treasury"."bank_accounts" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_bank_accounts_effective_from" ON "treasury"."bank_accounts" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_bank_transactions_org_created" ON "treasury"."bank_transactions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_reconciliation_matches_org_created" ON "treasury"."reconciliation_matches" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_reconciliation_matches_status" ON "treasury"."reconciliation_matches" ("status");

CREATE INDEX IF NOT EXISTS "ix_reconciliation_matches_transaction_id" ON "treasury"."reconciliation_matches" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_inbox_events_org_created" ON "integrations"."inbox_events" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_inbox_events_status" ON "integrations"."inbox_events" ("status");

CREATE INDEX IF NOT EXISTS "ix_outbox_events_org_created" ON "integrations"."outbox_events" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_audit_events_org_created" ON "audit"."audit_events" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_tax_calculation_runs_org_created" ON "tax"."tax_calculation_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_tax_calculation_runs_status" ON "tax"."tax_calculation_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_tax_calculation_runs_legal_entity_id" ON "tax"."tax_calculation_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_tax_calculation_runs_period_id" ON "tax"."tax_calculation_runs" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_payroll_runs_org_created" ON "payroll"."payroll_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_payroll_runs_status" ON "payroll"."payroll_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_payroll_runs_legal_entity_id" ON "payroll"."payroll_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_payroll_items_org_created" ON "payroll"."payroll_items" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_stock_movements_org_created" ON "inventory"."stock_movements" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_stock_movements_legal_entity_id" ON "inventory"."stock_movements" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_fixed_assets_org_created" ON "assets"."fixed_assets" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_fixed_assets_status" ON "assets"."fixed_assets" ("status");

CREATE INDEX IF NOT EXISTS "ix_fixed_assets_legal_entity_id" ON "assets"."fixed_assets" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budget_lines_org_created" ON "budget"."budget_lines" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_budget_lines_legal_entity_id" ON "budget"."budget_lines" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budget_lines_period_id" ON "budget"."budget_lines" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_decision_cases_org_created" ON "decision"."decision_cases" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_decision_cases_status" ON "decision"."decision_cases" ("status");

CREATE INDEX IF NOT EXISTS "ix_decision_cases_legal_entity_id" ON "decision"."decision_cases" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_decision_cases_period_id" ON "decision"."decision_cases" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_decision_cases_due_at" ON "decision"."decision_cases" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_decision_events_org_created" ON "decision"."decision_events" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_decision_approvals_org_created" ON "decision"."decision_approvals" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_decision_approvals_status" ON "decision"."decision_approvals" ("status");

CREATE INDEX IF NOT EXISTS "ix_authority_sources_org_created" ON "governance"."authority_sources" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_authority_sources_effective_from" ON "governance"."authority_sources" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_rule_definitions_org_created" ON "governance"."rule_definitions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_rule_versions_org_created" ON "governance"."rule_versions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_rule_versions_status" ON "governance"."rule_versions" ("status");

CREATE INDEX IF NOT EXISTS "ix_rule_versions_effective_from" ON "governance"."rule_versions" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_regulatory_change_cases_org_created" ON "governance"."regulatory_change_cases" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_regulatory_change_cases_status" ON "governance"."regulatory_change_cases" ("status");

CREATE INDEX IF NOT EXISTS "ix_regulatory_change_cases_due_at" ON "governance"."regulatory_change_cases" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_participant_data_owners_org_created" ON "intake"."participant_data_owners" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_participant_data_owners_participant_id" ON "intake"."participant_data_owners" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_submission_answers_org_created" ON "intake"."submission_answers" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_missing_requirements_org_created" ON "intake"."missing_requirements" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_missing_requirements_status" ON "intake"."missing_requirements" ("status");

CREATE INDEX IF NOT EXISTS "ix_missing_requirements_transaction_id" ON "intake"."missing_requirements" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_missing_requirements_due_at" ON "intake"."missing_requirements" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_document_relations_org_created" ON "documents"."document_relations" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_document_storage_objects_org_created" ON "documents"."document_storage_objects" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_workflow_tasks_org_created" ON "workflow"."workflow_tasks" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_workflow_tasks_status" ON "workflow"."workflow_tasks" ("status");

CREATE INDEX IF NOT EXISTS "ix_workflow_tasks_due_at" ON "workflow"."workflow_tasks" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_approval_policies_org_created" ON "workflow"."approval_policies" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_approval_policies_status" ON "workflow"."approval_policies" ("status");

CREATE INDEX IF NOT EXISTS "ix_approval_policies_effective_from" ON "workflow"."approval_policies" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_control_definitions_org_created" ON "controls"."control_definitions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_corrective_actions_org_created" ON "controls"."corrective_actions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_corrective_actions_status" ON "controls"."corrective_actions" ("status");

CREATE INDEX IF NOT EXISTS "ix_corrective_actions_due_at" ON "controls"."corrective_actions" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_subledger_balances_org_created" ON "accounting"."subledger_balances" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_subledger_balances_legal_entity_id" ON "accounting"."subledger_balances" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_subledger_balances_period_id" ON "accounting"."subledger_balances" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_journal_reversals_org_created" ON "accounting"."journal_reversals" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_sales_documents_org_created" ON "sales"."sales_documents" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_sales_documents_status" ON "sales"."sales_documents" ("status");

CREATE INDEX IF NOT EXISTS "ix_sales_documents_legal_entity_id" ON "sales"."sales_documents" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_sales_documents_transaction_id" ON "sales"."sales_documents" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_purchase_documents_org_created" ON "procurement"."purchase_documents" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_purchase_documents_legal_entity_id" ON "procurement"."purchase_documents" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_purchase_documents_transaction_id" ON "procurement"."purchase_documents" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_expense_reports_org_created" ON "expenses"."expense_reports" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_expense_reports_status" ON "expenses"."expense_reports" ("status");

CREATE INDEX IF NOT EXISTS "ix_expense_reports_legal_entity_id" ON "expenses"."expense_reports" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_expense_reports_transaction_id" ON "expenses"."expense_reports" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_expense_reports_participant_id" ON "expenses"."expense_reports" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_receivable_items_org_created" ON "receivables"."receivable_items" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_receivable_items_status" ON "receivables"."receivable_items" ("status");

CREATE INDEX IF NOT EXISTS "ix_receivable_items_legal_entity_id" ON "receivables"."receivable_items" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_receivable_items_transaction_id" ON "receivables"."receivable_items" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_payable_items_org_created" ON "payables"."payable_items" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_payable_items_status" ON "payables"."payable_items" ("status");

CREATE INDEX IF NOT EXISTS "ix_payable_items_legal_entity_id" ON "payables"."payable_items" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_payable_items_transaction_id" ON "payables"."payable_items" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_payment_orders_org_created" ON "treasury"."payment_orders" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_payment_orders_status" ON "treasury"."payment_orders" ("status");

CREATE INDEX IF NOT EXISTS "ix_payment_orders_legal_entity_id" ON "treasury"."payment_orders" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_payment_orders_transaction_id" ON "treasury"."payment_orders" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_employees_org_created" ON "payroll"."employees" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_employees_legal_entity_id" ON "payroll"."employees" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_payroll_incidents_org_created" ON "payroll"."payroll_incidents" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_payroll_incidents_status" ON "payroll"."payroll_incidents" ("status");

CREATE INDEX IF NOT EXISTS "ix_payroll_incidents_legal_entity_id" ON "payroll"."payroll_incidents" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_items_org_created" ON "inventory"."items" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_items_legal_entity_id" ON "inventory"."items" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_warehouses_org_created" ON "inventory"."warehouses" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_warehouses_legal_entity_id" ON "inventory"."warehouses" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budgets_org_created" ON "budget"."budgets" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_budgets_status" ON "budget"."budgets" ("status");

CREATE INDEX IF NOT EXISTS "ix_budgets_legal_entity_id" ON "budget"."budgets" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_dimensions_org_created" ON "config"."dimensions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_dimensions_legal_entity_id" ON "config"."dimensions" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_dimensions_effective_from" ON "config"."dimensions" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_module_configurations_org_created" ON "config"."module_configurations" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_module_configurations_status" ON "config"."module_configurations" ("status");

CREATE INDEX IF NOT EXISTS "ix_module_configurations_legal_entity_id" ON "config"."module_configurations" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_module_configurations_effective_from" ON "config"."module_configurations" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_close_runs_org_created" ON "close"."close_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_close_runs_status" ON "close"."close_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_close_runs_legal_entity_id" ON "close"."close_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_close_runs_period_id" ON "close"."close_runs" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_close_checklist_items_org_created" ON "close"."close_checklist_items" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_close_checklist_items_status" ON "close"."close_checklist_items" ("status");

CREATE INDEX IF NOT EXISTS "ix_report_runs_org_created" ON "reporting"."report_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_report_runs_status" ON "reporting"."report_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_report_runs_legal_entity_id" ON "reporting"."report_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_report_runs_period_id" ON "reporting"."report_runs" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_external_connections_org_created" ON "integrations"."external_connections" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_external_connections_status" ON "integrations"."external_connections" ("status");

CREATE INDEX IF NOT EXISTS "ix_module_contracts_org_created" ON "governance"."module_contracts" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_module_contracts_status" ON "governance"."module_contracts" ("status");

CREATE INDEX IF NOT EXISTS "ix_participant_consents_org_created" ON "intake"."participant_consents" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_participant_consents_participant_id" ON "intake"."participant_consents" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_participant_roles_org_created" ON "identity"."participant_roles" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_participant_roles_participant_id" ON "identity"."participant_roles" ("participant_id");

CREATE INDEX IF NOT EXISTS "ix_decision_comments_org_created" ON "decision"."decision_comments" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_checkpoint_definitions_org_created" ON "controls"."checkpoint_definitions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_decision_audit_snapshots_org_created" ON "audit"."decision_audit_snapshots" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_tax_period_obligations_org_created" ON "tax"."tax_period_obligations" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_tax_period_obligations_status" ON "tax"."tax_period_obligations" ("status");

CREATE INDEX IF NOT EXISTS "ix_tax_period_obligations_legal_entity_id" ON "tax"."tax_period_obligations" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_tax_period_obligations_period_id" ON "tax"."tax_period_obligations" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_tax_workpapers_org_created" ON "tax"."tax_workpapers" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_tax_workpapers_legal_entity_id" ON "tax"."tax_workpapers" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_tax_return_submissions_org_created" ON "tax"."tax_return_submissions" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_tax_return_submissions_status" ON "tax"."tax_return_submissions" ("status");

CREATE INDEX IF NOT EXISTS "ix_tax_return_submissions_legal_entity_id" ON "tax"."tax_return_submissions" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_social_security_runs_org_created" ON "payroll"."social_security_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_social_security_runs_status" ON "payroll"."social_security_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_social_security_runs_legal_entity_id" ON "payroll"."social_security_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_receivable_applications_org_created" ON "receivables"."receivable_applications" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_receivable_applications_status" ON "receivables"."receivable_applications" ("status");

CREATE INDEX IF NOT EXISTS "ix_receivable_applications_legal_entity_id" ON "receivables"."receivable_applications" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_receivable_applications_transaction_id" ON "receivables"."receivable_applications" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_payable_applications_org_created" ON "payables"."payable_applications" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_payable_applications_status" ON "payables"."payable_applications" ("status");

CREATE INDEX IF NOT EXISTS "ix_payable_applications_legal_entity_id" ON "payables"."payable_applications" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_payable_applications_transaction_id" ON "payables"."payable_applications" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_inventory_cost_layers_org_created" ON "inventory"."inventory_cost_layers" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_inventory_cost_layers_legal_entity_id" ON "inventory"."inventory_cost_layers" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_depreciation_runs_org_created" ON "assets"."depreciation_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_depreciation_runs_status" ON "assets"."depreciation_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_depreciation_runs_legal_entity_id" ON "assets"."depreciation_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_depreciation_runs_period_id" ON "assets"."depreciation_runs" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_budget_commitments_org_created" ON "budget"."budget_commitments" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_budget_commitments_status" ON "budget"."budget_commitments" ("status");

CREATE INDEX IF NOT EXISTS "ix_budget_commitments_legal_entity_id" ON "budget"."budget_commitments" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budget_commitments_transaction_id" ON "budget"."budget_commitments" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_audit_findings_org_created" ON "audit"."audit_findings" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_audit_findings_status" ON "audit"."audit_findings" ("status");

CREATE INDEX IF NOT EXISTS "ix_audit_findings_legal_entity_id" ON "audit"."audit_findings" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_audit_findings_transaction_id" ON "audit"."audit_findings" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_audit_findings_due_at" ON "audit"."audit_findings" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_sync_cursors_org_created" ON "integrations"."sync_cursors" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_sync_cursors_status" ON "integrations"."sync_cursors" ("status");

CREATE INDEX IF NOT EXISTS "ix_report_schedules_org_created" ON "reporting"."report_schedules" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_report_schedules_legal_entity_id" ON "reporting"."report_schedules" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_module_contract_tests_org_created" ON "governance"."module_contract_tests" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_transaction_lines_org_created" ON "operations"."transaction_lines" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_transaction_lines_legal_entity_id" ON "operations"."transaction_lines" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_transaction_lines_transaction_id" ON "operations"."transaction_lines" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_sales_document_lines_org_created" ON "sales"."sales_document_lines" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_purchase_document_lines_org_created" ON "procurement"."purchase_document_lines" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_fiscal_profiles_org_created" ON "config"."fiscal_profiles" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_fiscal_profiles_legal_entity_id" ON "config"."fiscal_profiles" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_accounting_policies_org_created" ON "config"."accounting_policies" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_accounting_policies_status" ON "config"."accounting_policies" ("status");

CREATE INDEX IF NOT EXISTS "ix_accounting_policies_legal_entity_id" ON "config"."accounting_policies" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_accounting_policies_effective_from" ON "config"."accounting_policies" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_cfdi_records_org_created" ON "tax"."cfdi_records" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_cfdi_records_legal_entity_id" ON "tax"."cfdi_records" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_authority_notices_org_created" ON "tax"."authority_notices" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_authority_notices_legal_entity_id" ON "tax"."authority_notices" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_practice_clients_org_created" ON "practice"."practice_clients" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_practice_clients_legal_entity_id" ON "practice"."practice_clients" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_engagements_org_created" ON "practice"."engagements" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_engagements_status" ON "practice"."engagements" ("status");

CREATE INDEX IF NOT EXISTS "ix_engagement_tasks_org_created" ON "practice"."engagement_tasks" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_engagement_tasks_status" ON "practice"."engagement_tasks" ("status");

CREATE INDEX IF NOT EXISTS "ix_engagement_tasks_period_id" ON "practice"."engagement_tasks" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_engagement_tasks_due_at" ON "practice"."engagement_tasks" ("due_at");

CREATE INDEX IF NOT EXISTS "ix_fee_schedules_org_created" ON "practice"."fee_schedules" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_fee_schedules_effective_from" ON "practice"."fee_schedules" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_public_programs_org_created" ON "government"."public_programs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_public_programs_status" ON "government"."public_programs" ("status");

CREATE INDEX IF NOT EXISTS "ix_public_programs_legal_entity_id" ON "government"."public_programs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_public_funds_org_created" ON "government"."public_funds" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_public_funds_legal_entity_id" ON "government"."public_funds" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budget_classifiers_org_created" ON "government"."budget_classifiers" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_budget_classifiers_legal_entity_id" ON "government"."budget_classifiers" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budget_classifiers_effective_from" ON "government"."budget_classifiers" ("effective_from");

CREATE INDEX IF NOT EXISTS "ix_budget_events_org_created" ON "government"."budget_events" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_budget_events_status" ON "government"."budget_events" ("status");

CREATE INDEX IF NOT EXISTS "ix_budget_events_legal_entity_id" ON "government"."budget_events" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_budget_events_transaction_id" ON "government"."budget_events" ("transaction_id");

CREATE INDEX IF NOT EXISTS "ix_public_report_runs_org_created" ON "government"."public_report_runs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_public_report_runs_status" ON "government"."public_report_runs" ("status");

CREATE INDEX IF NOT EXISTS "ix_public_report_runs_legal_entity_id" ON "government"."public_report_runs" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_public_report_runs_period_id" ON "government"."public_report_runs" ("period_id");

CREATE INDEX IF NOT EXISTS "ix_bank_statement_batches_org_created" ON "treasury"."bank_statement_batches" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_bank_statement_batches_legal_entity_id" ON "treasury"."bank_statement_batches" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_payment_confirmations_org_created" ON "treasury"."payment_confirmations" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_payment_confirmations_legal_entity_id" ON "treasury"."payment_confirmations" ("legal_entity_id");

CREATE INDEX IF NOT EXISTS "ix_decision_evidence_refs_org_created" ON "decision"."decision_evidence_refs" (organization_id, created_at DESC) WHERE created_at IS NOT NULL;

CREATE INDEX IF NOT EXISTS "ix_decision_evidence_refs_transaction_id" ON "decision"."decision_evidence_refs" ("transaction_id");

-- RLS: organization context must be set by trusted API after token validation.

CREATE OR REPLACE FUNCTION platform.current_organization_id() RETURNS uuid
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('app.organization_id', true), '')::uuid
$$;

CREATE OR REPLACE FUNCTION platform.current_user_id() RETURNS uuid
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('app.user_id', true), '')::uuid
$$;

ALTER TABLE "identity"."memberships" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "identity"."memberships" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_memberships" ON "identity"."memberships";

CREATE POLICY "org_scope_memberships" ON "identity"."memberships" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tenancy"."legal_entities" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tenancy"."legal_entities" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_legal_entities" ON "tenancy"."legal_entities";

CREATE POLICY "org_scope_legal_entities" ON "tenancy"."legal_entities" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "config"."accounting_periods" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "config"."accounting_periods" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_accounting_periods" ON "config"."accounting_periods";

CREATE POLICY "org_scope_accounting_periods" ON "config"."accounting_periods" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "master"."counterparties" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "master"."counterparties" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_counterparties" ON "master"."counterparties";

CREATE POLICY "org_scope_counterparties" ON "master"."counterparties" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "identity"."participants" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "identity"."participants" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_participants" ON "identity"."participants";

CREATE POLICY "org_scope_participants" ON "identity"."participants" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "identity"."participant_profile_versions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "identity"."participant_profile_versions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_participant_profile_versions" ON "identity"."participant_profile_versions";

CREATE POLICY "org_scope_participant_profile_versions" ON "identity"."participant_profile_versions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "documents"."documents" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "documents"."documents" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_documents" ON "documents"."documents";

CREATE POLICY "org_scope_documents" ON "documents"."documents" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "documents"."document_extractions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "documents"."document_extractions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_document_extractions" ON "documents"."document_extractions";

CREATE POLICY "org_scope_document_extractions" ON "documents"."document_extractions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."form_schemas" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."form_schemas" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_form_schemas" ON "intake"."form_schemas";

CREATE POLICY "org_scope_form_schemas" ON "intake"."form_schemas" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."data_requests" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."data_requests" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_data_requests" ON "intake"."data_requests";

CREATE POLICY "org_scope_data_requests" ON "intake"."data_requests" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."submissions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."submissions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_submissions" ON "intake"."submissions";

CREATE POLICY "org_scope_submissions" ON "intake"."submissions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "operations"."economic_events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "operations"."economic_events" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_economic_events" ON "operations"."economic_events";

CREATE POLICY "org_scope_economic_events" ON "operations"."economic_events" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "operations"."transactions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "operations"."transactions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_transactions" ON "operations"."transactions";

CREATE POLICY "org_scope_transactions" ON "operations"."transactions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "workflow"."workflow_cases" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "workflow"."workflow_cases" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_workflow_cases" ON "workflow"."workflow_cases";

CREATE POLICY "org_scope_workflow_cases" ON "workflow"."workflow_cases" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "workflow"."approvals" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "workflow"."approvals" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_approvals" ON "workflow"."approvals";

CREATE POLICY "org_scope_approvals" ON "workflow"."approvals" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "controls"."rule_versions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "controls"."rule_versions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_rule_versions" ON "controls"."rule_versions";

CREATE POLICY "org_scope_rule_versions" ON "controls"."rule_versions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "controls"."validation_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "controls"."validation_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_validation_runs" ON "controls"."validation_runs";

CREATE POLICY "org_scope_validation_runs" ON "controls"."validation_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "controls"."exceptions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "controls"."exceptions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_exceptions" ON "controls"."exceptions";

CREATE POLICY "org_scope_exceptions" ON "controls"."exceptions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "accounting"."chart_accounts" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "accounting"."chart_accounts" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_chart_accounts" ON "accounting"."chart_accounts";

CREATE POLICY "org_scope_chart_accounts" ON "accounting"."chart_accounts" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "accounting"."journal_entries" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "accounting"."journal_entries" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_journal_entries" ON "accounting"."journal_entries";

CREATE POLICY "org_scope_journal_entries" ON "accounting"."journal_entries" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "accounting"."journal_lines" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "accounting"."journal_lines" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_journal_lines" ON "accounting"."journal_lines";

CREATE POLICY "org_scope_journal_lines" ON "accounting"."journal_lines" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "treasury"."bank_accounts" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "treasury"."bank_accounts" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_bank_accounts" ON "treasury"."bank_accounts";

CREATE POLICY "org_scope_bank_accounts" ON "treasury"."bank_accounts" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "treasury"."bank_transactions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "treasury"."bank_transactions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_bank_transactions" ON "treasury"."bank_transactions";

CREATE POLICY "org_scope_bank_transactions" ON "treasury"."bank_transactions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "treasury"."reconciliation_matches" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "treasury"."reconciliation_matches" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_reconciliation_matches" ON "treasury"."reconciliation_matches";

CREATE POLICY "org_scope_reconciliation_matches" ON "treasury"."reconciliation_matches" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "integrations"."inbox_events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "integrations"."inbox_events" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_inbox_events" ON "integrations"."inbox_events";

CREATE POLICY "org_scope_inbox_events" ON "integrations"."inbox_events" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "integrations"."outbox_events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "integrations"."outbox_events" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_outbox_events" ON "integrations"."outbox_events";

CREATE POLICY "org_scope_outbox_events" ON "integrations"."outbox_events" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "audit"."audit_events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "audit"."audit_events" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_audit_events" ON "audit"."audit_events";

CREATE POLICY "org_scope_audit_events" ON "audit"."audit_events" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tax"."tax_calculation_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tax"."tax_calculation_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_tax_calculation_runs" ON "tax"."tax_calculation_runs";

CREATE POLICY "org_scope_tax_calculation_runs" ON "tax"."tax_calculation_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payroll"."payroll_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payroll"."payroll_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payroll_runs" ON "payroll"."payroll_runs";

CREATE POLICY "org_scope_payroll_runs" ON "payroll"."payroll_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payroll"."payroll_items" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payroll"."payroll_items" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payroll_items" ON "payroll"."payroll_items";

CREATE POLICY "org_scope_payroll_items" ON "payroll"."payroll_items" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "inventory"."stock_movements" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "inventory"."stock_movements" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_stock_movements" ON "inventory"."stock_movements";

CREATE POLICY "org_scope_stock_movements" ON "inventory"."stock_movements" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "assets"."fixed_assets" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "assets"."fixed_assets" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_fixed_assets" ON "assets"."fixed_assets";

CREATE POLICY "org_scope_fixed_assets" ON "assets"."fixed_assets" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "budget"."budget_lines" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "budget"."budget_lines" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_budget_lines" ON "budget"."budget_lines";

CREATE POLICY "org_scope_budget_lines" ON "budget"."budget_lines" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "decision"."decision_cases" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "decision"."decision_cases" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_decision_cases" ON "decision"."decision_cases";

CREATE POLICY "org_scope_decision_cases" ON "decision"."decision_cases" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "decision"."decision_events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "decision"."decision_events" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_decision_events" ON "decision"."decision_events";

CREATE POLICY "org_scope_decision_events" ON "decision"."decision_events" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "decision"."decision_approvals" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "decision"."decision_approvals" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_decision_approvals" ON "decision"."decision_approvals";

CREATE POLICY "org_scope_decision_approvals" ON "decision"."decision_approvals" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "governance"."authority_sources" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "governance"."authority_sources" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_authority_sources" ON "governance"."authority_sources";

CREATE POLICY "org_scope_authority_sources" ON "governance"."authority_sources" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "governance"."rule_definitions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "governance"."rule_definitions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_rule_definitions" ON "governance"."rule_definitions";

CREATE POLICY "org_scope_rule_definitions" ON "governance"."rule_definitions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "governance"."rule_versions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "governance"."rule_versions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_rule_versions" ON "governance"."rule_versions";

CREATE POLICY "org_scope_rule_versions" ON "governance"."rule_versions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "governance"."regulatory_change_cases" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "governance"."regulatory_change_cases" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_regulatory_change_cases" ON "governance"."regulatory_change_cases";

CREATE POLICY "org_scope_regulatory_change_cases" ON "governance"."regulatory_change_cases" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."participant_data_owners" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."participant_data_owners" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_participant_data_owners" ON "intake"."participant_data_owners";

CREATE POLICY "org_scope_participant_data_owners" ON "intake"."participant_data_owners" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."submission_answers" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."submission_answers" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_submission_answers" ON "intake"."submission_answers";

CREATE POLICY "org_scope_submission_answers" ON "intake"."submission_answers" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."missing_requirements" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."missing_requirements" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_missing_requirements" ON "intake"."missing_requirements";

CREATE POLICY "org_scope_missing_requirements" ON "intake"."missing_requirements" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "documents"."document_relations" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "documents"."document_relations" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_document_relations" ON "documents"."document_relations";

CREATE POLICY "org_scope_document_relations" ON "documents"."document_relations" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "documents"."document_storage_objects" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "documents"."document_storage_objects" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_document_storage_objects" ON "documents"."document_storage_objects";

CREATE POLICY "org_scope_document_storage_objects" ON "documents"."document_storage_objects" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "workflow"."workflow_tasks" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "workflow"."workflow_tasks" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_workflow_tasks" ON "workflow"."workflow_tasks";

CREATE POLICY "org_scope_workflow_tasks" ON "workflow"."workflow_tasks" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "workflow"."approval_policies" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "workflow"."approval_policies" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_approval_policies" ON "workflow"."approval_policies";

CREATE POLICY "org_scope_approval_policies" ON "workflow"."approval_policies" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "controls"."control_definitions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "controls"."control_definitions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_control_definitions" ON "controls"."control_definitions";

CREATE POLICY "org_scope_control_definitions" ON "controls"."control_definitions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "controls"."corrective_actions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "controls"."corrective_actions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_corrective_actions" ON "controls"."corrective_actions";

CREATE POLICY "org_scope_corrective_actions" ON "controls"."corrective_actions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "accounting"."subledger_balances" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "accounting"."subledger_balances" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_subledger_balances" ON "accounting"."subledger_balances";

CREATE POLICY "org_scope_subledger_balances" ON "accounting"."subledger_balances" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "accounting"."journal_reversals" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "accounting"."journal_reversals" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_journal_reversals" ON "accounting"."journal_reversals";

CREATE POLICY "org_scope_journal_reversals" ON "accounting"."journal_reversals" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "sales"."sales_documents" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "sales"."sales_documents" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_sales_documents" ON "sales"."sales_documents";

CREATE POLICY "org_scope_sales_documents" ON "sales"."sales_documents" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "procurement"."purchase_documents" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "procurement"."purchase_documents" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_purchase_documents" ON "procurement"."purchase_documents";

CREATE POLICY "org_scope_purchase_documents" ON "procurement"."purchase_documents" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "expenses"."expense_reports" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "expenses"."expense_reports" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_expense_reports" ON "expenses"."expense_reports";

CREATE POLICY "org_scope_expense_reports" ON "expenses"."expense_reports" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "receivables"."receivable_items" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "receivables"."receivable_items" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_receivable_items" ON "receivables"."receivable_items";

CREATE POLICY "org_scope_receivable_items" ON "receivables"."receivable_items" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payables"."payable_items" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payables"."payable_items" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payable_items" ON "payables"."payable_items";

CREATE POLICY "org_scope_payable_items" ON "payables"."payable_items" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "treasury"."payment_orders" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "treasury"."payment_orders" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payment_orders" ON "treasury"."payment_orders";

CREATE POLICY "org_scope_payment_orders" ON "treasury"."payment_orders" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payroll"."employees" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payroll"."employees" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_employees" ON "payroll"."employees";

CREATE POLICY "org_scope_employees" ON "payroll"."employees" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payroll"."payroll_incidents" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payroll"."payroll_incidents" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payroll_incidents" ON "payroll"."payroll_incidents";

CREATE POLICY "org_scope_payroll_incidents" ON "payroll"."payroll_incidents" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "inventory"."items" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "inventory"."items" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_items" ON "inventory"."items";

CREATE POLICY "org_scope_items" ON "inventory"."items" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "inventory"."warehouses" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "inventory"."warehouses" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_warehouses" ON "inventory"."warehouses";

CREATE POLICY "org_scope_warehouses" ON "inventory"."warehouses" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "budget"."budgets" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "budget"."budgets" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_budgets" ON "budget"."budgets";

CREATE POLICY "org_scope_budgets" ON "budget"."budgets" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "config"."dimensions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "config"."dimensions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_dimensions" ON "config"."dimensions";

CREATE POLICY "org_scope_dimensions" ON "config"."dimensions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "config"."module_configurations" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "config"."module_configurations" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_module_configurations" ON "config"."module_configurations";

CREATE POLICY "org_scope_module_configurations" ON "config"."module_configurations" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "close"."close_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "close"."close_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_close_runs" ON "close"."close_runs";

CREATE POLICY "org_scope_close_runs" ON "close"."close_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "close"."close_checklist_items" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "close"."close_checklist_items" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_close_checklist_items" ON "close"."close_checklist_items";

CREATE POLICY "org_scope_close_checklist_items" ON "close"."close_checklist_items" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "reporting"."report_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "reporting"."report_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_report_runs" ON "reporting"."report_runs";

CREATE POLICY "org_scope_report_runs" ON "reporting"."report_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "integrations"."external_connections" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "integrations"."external_connections" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_external_connections" ON "integrations"."external_connections";

CREATE POLICY "org_scope_external_connections" ON "integrations"."external_connections" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "governance"."module_contracts" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "governance"."module_contracts" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_module_contracts" ON "governance"."module_contracts";

CREATE POLICY "org_scope_module_contracts" ON "governance"."module_contracts" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "intake"."participant_consents" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "intake"."participant_consents" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_participant_consents" ON "intake"."participant_consents";

CREATE POLICY "org_scope_participant_consents" ON "intake"."participant_consents" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "identity"."participant_roles" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "identity"."participant_roles" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_participant_roles" ON "identity"."participant_roles";

CREATE POLICY "org_scope_participant_roles" ON "identity"."participant_roles" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "decision"."decision_comments" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "decision"."decision_comments" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_decision_comments" ON "decision"."decision_comments";

CREATE POLICY "org_scope_decision_comments" ON "decision"."decision_comments" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "controls"."checkpoint_definitions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "controls"."checkpoint_definitions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_checkpoint_definitions" ON "controls"."checkpoint_definitions";

CREATE POLICY "org_scope_checkpoint_definitions" ON "controls"."checkpoint_definitions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "audit"."decision_audit_snapshots" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "audit"."decision_audit_snapshots" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_decision_audit_snapshots" ON "audit"."decision_audit_snapshots";

CREATE POLICY "org_scope_decision_audit_snapshots" ON "audit"."decision_audit_snapshots" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tax"."tax_period_obligations" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tax"."tax_period_obligations" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_tax_period_obligations" ON "tax"."tax_period_obligations";

CREATE POLICY "org_scope_tax_period_obligations" ON "tax"."tax_period_obligations" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tax"."tax_workpapers" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tax"."tax_workpapers" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_tax_workpapers" ON "tax"."tax_workpapers";

CREATE POLICY "org_scope_tax_workpapers" ON "tax"."tax_workpapers" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tax"."tax_return_submissions" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tax"."tax_return_submissions" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_tax_return_submissions" ON "tax"."tax_return_submissions";

CREATE POLICY "org_scope_tax_return_submissions" ON "tax"."tax_return_submissions" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payroll"."social_security_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payroll"."social_security_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_social_security_runs" ON "payroll"."social_security_runs";

CREATE POLICY "org_scope_social_security_runs" ON "payroll"."social_security_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "receivables"."receivable_applications" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "receivables"."receivable_applications" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_receivable_applications" ON "receivables"."receivable_applications";

CREATE POLICY "org_scope_receivable_applications" ON "receivables"."receivable_applications" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "payables"."payable_applications" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "payables"."payable_applications" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payable_applications" ON "payables"."payable_applications";

CREATE POLICY "org_scope_payable_applications" ON "payables"."payable_applications" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "inventory"."inventory_cost_layers" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "inventory"."inventory_cost_layers" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_inventory_cost_layers" ON "inventory"."inventory_cost_layers";

CREATE POLICY "org_scope_inventory_cost_layers" ON "inventory"."inventory_cost_layers" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "assets"."depreciation_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "assets"."depreciation_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_depreciation_runs" ON "assets"."depreciation_runs";

CREATE POLICY "org_scope_depreciation_runs" ON "assets"."depreciation_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "budget"."budget_commitments" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "budget"."budget_commitments" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_budget_commitments" ON "budget"."budget_commitments";

CREATE POLICY "org_scope_budget_commitments" ON "budget"."budget_commitments" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "audit"."audit_findings" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "audit"."audit_findings" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_audit_findings" ON "audit"."audit_findings";

CREATE POLICY "org_scope_audit_findings" ON "audit"."audit_findings" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "integrations"."sync_cursors" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "integrations"."sync_cursors" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_sync_cursors" ON "integrations"."sync_cursors";

CREATE POLICY "org_scope_sync_cursors" ON "integrations"."sync_cursors" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "reporting"."report_schedules" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "reporting"."report_schedules" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_report_schedules" ON "reporting"."report_schedules";

CREATE POLICY "org_scope_report_schedules" ON "reporting"."report_schedules" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "governance"."module_contract_tests" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "governance"."module_contract_tests" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_module_contract_tests" ON "governance"."module_contract_tests";

CREATE POLICY "org_scope_module_contract_tests" ON "governance"."module_contract_tests" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "operations"."transaction_lines" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "operations"."transaction_lines" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_transaction_lines" ON "operations"."transaction_lines";

CREATE POLICY "org_scope_transaction_lines" ON "operations"."transaction_lines" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "sales"."sales_document_lines" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "sales"."sales_document_lines" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_sales_document_lines" ON "sales"."sales_document_lines";

CREATE POLICY "org_scope_sales_document_lines" ON "sales"."sales_document_lines" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "procurement"."purchase_document_lines" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "procurement"."purchase_document_lines" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_purchase_document_lines" ON "procurement"."purchase_document_lines";

CREATE POLICY "org_scope_purchase_document_lines" ON "procurement"."purchase_document_lines" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "config"."fiscal_profiles" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "config"."fiscal_profiles" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_fiscal_profiles" ON "config"."fiscal_profiles";

CREATE POLICY "org_scope_fiscal_profiles" ON "config"."fiscal_profiles" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "config"."accounting_policies" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "config"."accounting_policies" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_accounting_policies" ON "config"."accounting_policies";

CREATE POLICY "org_scope_accounting_policies" ON "config"."accounting_policies" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tax"."cfdi_records" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tax"."cfdi_records" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_cfdi_records" ON "tax"."cfdi_records";

CREATE POLICY "org_scope_cfdi_records" ON "tax"."cfdi_records" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "tax"."authority_notices" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "tax"."authority_notices" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_authority_notices" ON "tax"."authority_notices";

CREATE POLICY "org_scope_authority_notices" ON "tax"."authority_notices" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "practice"."practice_clients" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "practice"."practice_clients" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_practice_clients" ON "practice"."practice_clients";

CREATE POLICY "org_scope_practice_clients" ON "practice"."practice_clients" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "practice"."engagements" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "practice"."engagements" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_engagements" ON "practice"."engagements";

CREATE POLICY "org_scope_engagements" ON "practice"."engagements" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "practice"."engagement_tasks" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "practice"."engagement_tasks" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_engagement_tasks" ON "practice"."engagement_tasks";

CREATE POLICY "org_scope_engagement_tasks" ON "practice"."engagement_tasks" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "practice"."fee_schedules" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "practice"."fee_schedules" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_fee_schedules" ON "practice"."fee_schedules";

CREATE POLICY "org_scope_fee_schedules" ON "practice"."fee_schedules" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "government"."public_programs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "government"."public_programs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_public_programs" ON "government"."public_programs";

CREATE POLICY "org_scope_public_programs" ON "government"."public_programs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "government"."public_funds" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "government"."public_funds" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_public_funds" ON "government"."public_funds";

CREATE POLICY "org_scope_public_funds" ON "government"."public_funds" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "government"."budget_classifiers" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "government"."budget_classifiers" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_budget_classifiers" ON "government"."budget_classifiers";

CREATE POLICY "org_scope_budget_classifiers" ON "government"."budget_classifiers" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "government"."budget_events" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "government"."budget_events" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_budget_events" ON "government"."budget_events";

CREATE POLICY "org_scope_budget_events" ON "government"."budget_events" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "government"."public_report_runs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "government"."public_report_runs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_public_report_runs" ON "government"."public_report_runs";

CREATE POLICY "org_scope_public_report_runs" ON "government"."public_report_runs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "treasury"."bank_statement_batches" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "treasury"."bank_statement_batches" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_bank_statement_batches" ON "treasury"."bank_statement_batches";

CREATE POLICY "org_scope_bank_statement_batches" ON "treasury"."bank_statement_batches" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "treasury"."payment_confirmations" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "treasury"."payment_confirmations" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_payment_confirmations" ON "treasury"."payment_confirmations";

CREATE POLICY "org_scope_payment_confirmations" ON "treasury"."payment_confirmations" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());

ALTER TABLE "decision"."decision_evidence_refs" ENABLE ROW LEVEL SECURITY;

ALTER TABLE "decision"."decision_evidence_refs" FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "org_scope_decision_evidence_refs" ON "decision"."decision_evidence_refs";

CREATE POLICY "org_scope_decision_evidence_refs" ON "decision"."decision_evidence_refs" USING (organization_id = platform.current_organization_id()) WITH CHECK (organization_id = platform.current_organization_id());


CREATE OR REPLACE FUNCTION accounting.assert_journal_entry_balanced(p_entry_id uuid, p_org_id uuid)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_debit numeric(20,6); v_credit numeric(20,6); v_count integer;
BEGIN
  SELECT COALESCE(SUM(debit),0), COALESCE(SUM(credit),0), COUNT(*)
    INTO v_debit, v_credit, v_count
    FROM accounting.journal_lines
   WHERE journal_entry_id = p_entry_id AND organization_id = p_org_id;
  IF v_count < 2 OR v_debit <> v_credit OR v_debit = 0 THEN
    RAISE EXCEPTION 'Unbalanced or incomplete journal entry %: debit %, credit %, lines %', p_entry_id, v_debit, v_credit, v_count
      USING ERRCODE = '23514';
  END IF;
  IF EXISTS (
    SELECT 1 FROM accounting.journal_lines jl
    JOIN accounting.journal_entries je ON je.id=jl.journal_entry_id AND je.organization_id=jl.organization_id
    WHERE jl.journal_entry_id=p_entry_id AND jl.organization_id=p_org_id
      AND jl.currency_code <> je.currency_code
  ) THEN
    RAISE EXCEPTION 'Journal line functional currency differs from journal header currency' USING ERRCODE = '23514';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION accounting.guard_posted_journal()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_status text; v_entry_id uuid; v_org_id uuid;
BEGIN
  IF TG_TABLE_NAME = 'journal_entries' THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'Journal entries cannot be deleted; use reversal/correction.' USING ERRCODE='55000';
    END IF;
    IF TG_OP = 'INSERT' AND NEW.status <> 'draft' THEN
      RAISE EXCEPTION 'Journal entries must be inserted as draft and advanced through controlled functions.' USING ERRCODE='55000';
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status = 'posted' THEN
      RAISE EXCEPTION 'Posted journal entries are immutable; use reversal/correction.' USING ERRCODE='55000';
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status = 'approved' AND (NEW.status <> 'posted' OR (to_jsonb(NEW) - 'status' - 'posted_at' - 'posted_by') IS DISTINCT FROM (to_jsonb(OLD) - 'status' - 'posted_at' - 'posted_by')) THEN
      RAISE EXCEPTION 'Approved journal content is immutable; only controlled posting is allowed.' USING ERRCODE='55000';
    END IF;
    IF NEW.status = 'posted' THEN
      IF NOT EXISTS (SELECT 1 FROM config.accounting_periods p WHERE p.id=NEW.period_id AND p.organization_id=NEW.organization_id AND p.status='open') THEN
        RAISE EXCEPTION 'Accounting period is not open' USING ERRCODE='23514';
      END IF;
      PERFORM accounting.assert_journal_entry_balanced(NEW.id, NEW.organization_id);
    END IF;
    RETURN NEW;
  ELSE
    IF TG_OP = 'DELETE' THEN
      v_entry_id := OLD.journal_entry_id; v_org_id := OLD.organization_id;
    ELSE
      v_entry_id := NEW.journal_entry_id; v_org_id := NEW.organization_id;
    END IF;
    SELECT status INTO v_status FROM accounting.journal_entries
     WHERE id=v_entry_id AND organization_id=v_org_id;
    IF v_status IN ('approved','posted') THEN
      RAISE EXCEPTION 'Lines of an approved/posted journal are immutable; use a new correction entry.' USING ERRCODE='55000';
    END IF;
    IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;
END $$;

DROP TRIGGER IF EXISTS trg_guard_posted_journal ON accounting.journal_entries;
CREATE TRIGGER trg_guard_posted_journal BEFORE INSERT OR UPDATE OR DELETE ON accounting.journal_entries
FOR EACH ROW EXECUTE FUNCTION accounting.guard_posted_journal();
DROP TRIGGER IF EXISTS trg_guard_posted_journal_lines ON accounting.journal_lines;
CREATE TRIGGER trg_guard_posted_journal_lines BEFORE INSERT OR UPDATE OR DELETE ON accounting.journal_lines
FOR EACH ROW EXECUTE FUNCTION accounting.guard_posted_journal();

CREATE OR REPLACE FUNCTION accounting.approve_journal_entry(p_entry_id uuid, p_org_id uuid, p_approver_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_transaction_id uuid; v_state text; v_workflow_case_id uuid;
BEGIN
  IF platform.current_organization_id() IS DISTINCT FROM p_org_id OR NULLIF(current_setting('app.user_id', true), '')::uuid IS DISTINCT FROM p_approver_id THEN
    RAISE EXCEPTION 'Organization or actor context mismatch' USING ERRCODE='42501';
  END IF;
  SELECT transaction_id INTO v_transaction_id FROM accounting.journal_entries
   WHERE id=p_entry_id AND organization_id=p_org_id AND status='draft' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Draft journal not found' USING ERRCODE='P0002'; END IF;
  SELECT id, state INTO v_workflow_case_id, v_state FROM workflow.workflow_cases
   WHERE transaction_id=v_transaction_id AND organization_id=p_org_id
   ORDER BY started_at DESC LIMIT 1;
  IF v_state IS NULL OR v_state NOT IN ('approved','completed') THEN
    RAISE EXCEPTION 'Workflow approval is incomplete' USING ERRCODE='23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM workflow.approvals a WHERE a.workflow_case_id=v_workflow_case_id AND a.organization_id=p_org_id AND a.approver_user_id=p_approver_id AND a.decision='approved') THEN
    RAISE EXCEPTION 'Approver is not recorded in the approved workflow' USING ERRCODE='42501';
  END IF;
  IF EXISTS (
    SELECT 1 FROM (
      SELECT DISTINCT ON (checkpoint_key) checkpoint_key,status
        FROM controls.validation_runs
       WHERE transaction_id=v_transaction_id AND organization_id=p_org_id
       ORDER BY checkpoint_key, executed_at DESC
    ) latest WHERE latest.status IN ('review','block')
  ) THEN
    RAISE EXCEPTION 'Transaction has unresolved REVIEW/BLOCK checkpoints' USING ERRCODE='23514';
  END IF;
  PERFORM accounting.assert_journal_entry_balanced(p_entry_id,p_org_id);
  UPDATE accounting.journal_entries
     SET status='approved', approved_by=p_approver_id, approved_at=now()
   WHERE id=p_entry_id AND organization_id=p_org_id AND status='draft';
END $$;

CREATE OR REPLACE FUNCTION accounting.post_journal_entry(p_entry_id uuid, p_org_id uuid, p_actor_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE v_period_id uuid; v_status text; v_entity_id uuid; v_transaction_id uuid; v_entry_date date; v_required jsonb; v_decision_case_id uuid;
BEGIN
  IF platform.current_organization_id() IS DISTINCT FROM p_org_id OR NULLIF(current_setting('app.user_id', true), '')::uuid IS DISTINCT FROM p_actor_id THEN
    RAISE EXCEPTION 'Organization or actor context mismatch' USING ERRCODE='42501';
  END IF;
  SELECT period_id, status, legal_entity_id, transaction_id, entry_date, decision_case_id
    INTO v_period_id, v_status, v_entity_id, v_transaction_id, v_entry_date, v_decision_case_id
    FROM accounting.journal_entries
   WHERE id=p_entry_id AND organization_id=p_org_id
   FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Journal entry not found in organization scope' USING ERRCODE='P0002'; END IF;
  IF v_status <> 'approved' THEN RAISE EXCEPTION 'Journal entry must pass approve_journal_entry before posting' USING ERRCODE='23514'; END IF;
  IF NOT EXISTS (SELECT 1 FROM config.accounting_periods WHERE id=v_period_id AND organization_id=p_org_id AND legal_entity_id=v_entity_id AND status='open' AND v_entry_date BETWEEN starts_on AND ends_on) THEN
    RAISE EXCEPTION 'Accounting period is not open or entry date is outside the period' USING ERRCODE='23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM operations.transactions t WHERE t.id=v_transaction_id AND t.organization_id=p_org_id AND t.legal_entity_id=v_entity_id AND t.status='approved') THEN
    RAISE EXCEPTION 'Source transaction is not approved' USING ERRCODE='23514';
  END IF;
  SELECT required_checkpoints INTO v_required FROM workflow.workflow_cases
   WHERE transaction_id=v_transaction_id AND organization_id=p_org_id AND state IN ('approved','completed')
   ORDER BY started_at DESC LIMIT 1;
  IF v_required IS NULL OR jsonb_array_length(v_required)=0 THEN RAISE EXCEPTION 'Approved workflow and non-empty checkpoint policy not found' USING ERRCODE='23514'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(v_required) req(checkpoint_key)
     WHERE NOT EXISTS (
       SELECT 1 FROM controls.validation_runs vr
        WHERE vr.transaction_id=v_transaction_id AND vr.organization_id=p_org_id
          AND vr.checkpoint_key=req.checkpoint_key
          AND vr.status IN ('pass','warn','not_applicable')
          AND vr.executed_at=(SELECT MAX(vr2.executed_at) FROM controls.validation_runs vr2
                              WHERE vr2.transaction_id=v_transaction_id AND vr2.organization_id=p_org_id
                                AND vr2.checkpoint_key=req.checkpoint_key)
     )
  ) THEN RAISE EXCEPTION 'One or more required checkpoints are missing or not passing' USING ERRCODE='23514'; END IF;
  IF EXISTS (
    SELECT 1 FROM controls.validation_runs vr
     WHERE vr.transaction_id=v_transaction_id AND vr.organization_id=p_org_id
       AND vr.status IN ('review','block')
       AND vr.executed_at=(SELECT MAX(vr2.executed_at) FROM controls.validation_runs vr2
                            WHERE vr2.transaction_id=vr.transaction_id AND vr2.organization_id=vr.organization_id
                              AND vr2.checkpoint_key=vr.checkpoint_key)
  ) THEN RAISE EXCEPTION 'Latest checkpoint results contain REVIEW/BLOCK' USING ERRCODE='23514'; END IF;
  IF v_decision_case_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM decision.decision_cases d WHERE d.id=v_decision_case_id AND d.organization_id=p_org_id
      AND d.status='decided' AND d.decision_code IN ('approve','select_alternative')
  ) THEN RAISE EXCEPTION 'Required professional decision is not approved' USING ERRCODE='23514'; END IF;
  PERFORM accounting.assert_journal_entry_balanced(p_entry_id,p_org_id);
  UPDATE accounting.journal_entries SET status='posted', posted_at=now(), posted_by=p_actor_id WHERE id=p_entry_id AND organization_id=p_org_id;
  UPDATE operations.transactions SET status='posted' WHERE id=v_transaction_id AND organization_id=p_org_id AND status='approved';
END $$;


REVOKE ALL ON FUNCTION accounting.assert_journal_entry_balanced(uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.guard_posted_journal() FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.approve_journal_entry(uuid,uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION accounting.post_journal_entry(uuid,uuid,uuid) FROM PUBLIC;

COMMIT;
