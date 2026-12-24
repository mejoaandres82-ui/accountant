import { describe, expect, it } from "vitest";
import {
  parseSyncfyWebhookNotification
} from "../src/syncfy-bank-feed";

describe("Syncfy native webhook contract", () => {
  it("accepts credential creation notifications with endpoint arrays and no flat credential id", () => {
    const parsed = parseSyncfyWebhookNotification({
      event: "credential_create",
      id_user: "syncfy-user-123",
      id_job_uuid: "job-123",
      endpoints: {
        credential: ["/v1/credentials/credential-123"]
      }
    });
    expect(parsed).toMatchObject({
      providerUserRef: "syncfy-user-123",
      eventType: "credential_create",
      credentialRef: null,
      credentialEndpoints: ["/v1/credentials/credential-123"],
      eventReference: "job-123",
      executing: false
    });
  });

  it("accepts refresh events only when account and transaction endpoint arrays are present", () => {
    const parsed = parseSyncfyWebhookNotification({
      event: "refresh",
      id_user: "syncfy-user-123",
      id_credential: "credential-123",
      id_job: "job-456",
      endpoints: {
        credential: ["/v1/credentials/credential-123"],
        accounts: ["https://sync.paybook.com/v1/accounts?credential=credential-123"],
        transactions: ["https://opendata-api.syncfy.com/v1/transactions?credential=credential-123"]
      }
    });
    expect(parsed.eventType).toBe("refresh");
    expect(parsed.credentialRef).toBe("credential-123");
    expect(parsed.accountEndpoints).toHaveLength(1);
    expect(parsed.transactionEndpoints).toHaveLength(1);
    expect(parsed.eventReference).toBe("job-456");
  });

  it("accepts an executing notification for handshake acknowledgement", () => {
    const parsed = parseSyncfyWebhookNotification({
      event: "credential_update",
      id_user: "syncfy-user-123",
      is_executing: 1,
      endpoints: { credential: ["/v1/credentials/credential-123"] }
    });
    expect(parsed.executing).toBe(true);
  });

  it("rejects arbitrary hosts, path traversal and endpoints from another resource", () => {
    expect(() => parseSyncfyWebhookNotification({
      event: "credential_create",
      id_user: "syncfy-user-123",
      endpoints: { credential: ["https://attacker.example/v1/credentials/credential-123"] }
    })).toThrow(/untrusted endpoint/);

    expect(() => parseSyncfyWebhookNotification({
      event: "credential_create",
      id_user: "syncfy-user-123",
      endpoints: { credential: ["/v1/users/syncfy-user-123"] }
    })).toThrow(/untrusted endpoint/);

    expect(() => parseSyncfyWebhookNotification({
      event: "credential_create",
      id_user: "syncfy-user-123",
      endpoints: { credential: ["/v1/credentials/../users/syncfy-user-123"] }
    })).toThrow(/untrusted endpoint/);
  });

  it("rejects malformed event types, missing tenant binding and incomplete refresh events", () => {
    expect(() => parseSyncfyWebhookNotification({
      event: "unknown",
      id_user: "syncfy-user-123",
      endpoints: { credential: ["/v1/credentials/credential-123"] }
    })).toThrow(/not supported/);

    expect(() => parseSyncfyWebhookNotification({
      event: "credential_create",
      endpoints: { credential: ["/v1/credentials/credential-123"] }
    })).toThrow(/id_user/);

    expect(() => parseSyncfyWebhookNotification({
      event: "refresh",
      id_user: "syncfy-user-123",
      endpoints: {
        credential: ["/v1/credentials/credential-123"],
        accounts: [],
        transactions: []
      }
    })).toThrow(/missing account or transaction endpoints/);
  });
});
