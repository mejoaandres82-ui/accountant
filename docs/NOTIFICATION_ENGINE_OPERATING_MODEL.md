# In-app notification and escalation engine

## Purpose and scope

This service removes manual follow-up for routine document deadlines and review queues. It creates durable in-app notices for the exact client or firm user who needs to act. It does not send email, SMS or WhatsApp messages.

## Runtime schedule

- Cloudflare Worker Cron Trigger: `*/15 * * * *` (every 15 minutes).
- Scheduled handler calls `platform.dispatch_due_client_notifications(250)` through the dedicated `HYPERDRIVE` connection.
- A single run inspects up to 250 due/open tasks, 250 submitted/review-pending tasks and creates notices transactionally.
- The portal refreshes its inbox after organization load and once per minute while its tab is visible.
- If a scheduled invocation fails, the next scheduled execution re-evaluates the task state. Insert keys make the dispatch safe to repeat.

## Reminder policy

| Audience | Trigger | Priority | Intended action |
|---|---|---|---|
| Client | Due within 24 hours | Normal | Submit the requested private document reference |
| Client | Due date reached (less than 24 hours overdue) | High | Complete the outstanding item |
| Client | 1 day overdue | High | Complete or contact the firm |
| Client | 3 days overdue | High | Resolve the overdue request |
| Client | 7 days overdue | Urgent | Escalated notice that the firm is also alerted |
| Firm staff | Due date reached | High | Track the outstanding client item |
| Firm staff | 1 day overdue | High | First escalation |
| Firm staff | 3 days overdue | High | Review the client blocker and follow up |
| Firm staff | 7 days overdue | Urgent | Priority intervention by the firm |
| Firm staff | Submission waiting for review for 1 day | Normal | Review the submitted reference |
| Firm staff | Submission waiting for review for 3 days | High | Clear the delayed review |
| Firm staff | Submission waiting for review for 7 days | Urgent | Assign a reviewer or resolve the exception |

A notice is created only for tasks in `requested` or `needs_correction` for deadline reminders, and `submitted` for review queue reminders. Accepted and waived tasks stop generating reminders. A task with no due date is not included in the deadline reminder policy.

The 1/3/7-day stages are threshold-based. If a cron run is missed for several days, the next run catches up by inserting each threshold notice that has not yet been created. The notices may therefore appear together after a long outage.

## Recipients

- Client notices go only to the active `assigned_client_user_id` on the task.
- Firm escalations and review reminders go to active organization members whose role has an explicit `client.task.manage` or wildcard permission.
- In-app notification reads and read-state updates are restricted to the current authenticated user and organization.
- Task titles may appear in the notice body. Customer email addresses, document source URLs, access tokens and invitation tokens are not included in notification metadata or Worker logs.

## Data integrity and deduplication

- Migration: `specification/v4/migrations/0009_client_notification_escalation_engine.sql`.
- Notifications are stored in `practice.in_app_notifications`.
- Unique key: `(organization_id, recipient_user_id, dedupe_key)`.
- Dedupe keys bind the reminder stage to the task and the deadline/submission timestamp. A repeated Cron Trigger run inserts zero duplicates.
- Read state is represented by `read_at`; only this column can be updated by `nodaltra_api_runtime`.
- Each notification has a `resource_type` and `resource_id` pointing to the relevant client request task. The UI does not expose arbitrary notification metadata as HTML.

## Security model

- `nodaltra_worker_runtime` remains `NOLOGIN`, `NOSUPERUSER`, `NOBYPASSRLS`.
- The dispatcher is a `SECURITY DEFINER` function owned by `nodaltra_worker_runtime`; callers cannot `SET ROLE` to this identity.
- A narrowly scoped RLS policy allows the non-login worker role to read task and membership rows needed for global dispatch and to insert notification rows. The existing per-tenant and per-recipient policies remain in force for regular users.
- The API can execute the dispatcher function but cannot insert notifications directly.
- Clients can select/update only their own notification rows. The database grant permits updating only `read_at`.
- Notifications contain no document URLs or file contents. R2 and binary uploads are not part of this engine.

## Current communication boundary

These are in-app notices only. No outbound email provider, WhatsApp Business API, SMS gateway, message delivery adapter or delivery receipt is configured. Copy-link/WhatsApp invitation sharing remains user-initiated. An in-app notice must never be presented as an email or WhatsApp message sent.

## API

- `GET /api/v1/orgs/{orgId}/notifications?limit=50&unreadOnly=true`: recipient-scoped inbox and unread count.
- `PATCH /api/v1/orgs/{orgId}/notifications/{notificationId}/read`: mark the current user's notification read.
- The scheduled handler invokes the SQL dispatcher; there is no public HTTP endpoint for triggering a global dispatch.

## Acceptance and release gates

- Clean PostgreSQL 17 applies migrations 0001–0009 in order.
- Dispatcher creates the expected client, staff overdue, and staff review notifications for synthetic data.
- Re-running the dispatcher creates zero duplicate notifications.
- A client cannot read staff notices or a second client's notices.
- Staff cannot read client-specific notification rows.
- API runtime cannot insert notices or update notification content; it can update only `read_at`.
- Worker runtime has no login, superuser or RLS-bypass attributes.
- Worker Cron Trigger is present in the deployed Wrangler configuration and a staging run is observed.
- External email/SMS/WhatsApp delivery is not part of acceptance until an approved adapter is added and provider delivery is verified.
