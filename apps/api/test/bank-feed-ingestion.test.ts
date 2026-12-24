import { describe, expect, it } from "vitest";
import {
  parseNormalizedBankFeedEvent,
  verifyBankFeedSignature
} from "../src/bank-feed-ingestion";

const validEvent = {
  eventId: "evt_2026_12_23_001",
  eventType: "transactions.updated",
  connectionRef: "opaque-connection-ref",
  accountRef: "opaque-account-ref",
  periodStart: "2026-12-01",
  periodEnd: "2026-12-02",
  currencyCode: "MXN",
  openingBalance: "1000.00",
  closingBalance: "925.00",
  transactions: [
    {
      providerTransactionId: "provider-tx-1",
      bookingDate: "2026-12-01",
      valueDate: null,
      amount: "-100.00",
      description: "Compra de insumos",
      reference: "OP-100"
    },
    {
      providerTransactionId: "provider-tx-2",
      bookingDate: "2026-12-02",
      valueDate: "2026-12-02",
      amount: "25.00",
      description: "Reembolso",
      reference: "OP-101"
    }
  ]
};

async function signedHeader(raw: string, secret: string, timestamp: number): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]
  );
  const signature = await crypto.subtle.sign(
    "HMAC", key, new TextEncoder().encode(`${timestamp}.${raw}`)
  );
  const hex = Array.from(new Uint8Array(signature), byte => byte.toString(16).padStart(2, "0")).join("");
  return `t=${timestamp},v1=${hex}`;
}

describe("automatic bank feed event contract", () => {
  it("validates provider-normalized transactions and exact balance arithmetic", () => {
    const parsed = parseNormalizedBankFeedEvent(validEvent);
    expect(parsed.transactions).toHaveLength(2);
    expect(parsed.currencyCode).toBe("MXN");
    expect(parsed.openingBalance).toBe("1000.00");
    expect(parsed.closingBalance).toBe("925.00");
  });

  it("rejects incomplete balance pairs and arithmetic mismatches", () => {
    expect(() => parseNormalizedBankFeedEvent({ ...validEvent, closingBalance: null }))
      .toThrow(/supplied together/);
    expect(() => parseNormalizedBankFeedEvent({ ...validEvent, closingBalance: "950.00" }))
      .toThrow(/must equal closing balance/);
  });

  it("rejects duplicate provider transaction ids and out-of-period dates", () => {
    const transactions = [...validEvent.transactions, { ...validEvent.transactions[0] }];
    expect(() => parseNormalizedBankFeedEvent({ ...validEvent, transactions }))
      .toThrow(/duplicate provider transaction/);
    expect(() => parseNormalizedBankFeedEvent({
      ...validEvent,
      transactions: [{ ...validEvent.transactions[0], bookingDate: "2026-12-03" }]
    })).toThrow(/declared event period/);
  });

  it("rejects binary floating-point number amounts, unsupported precision and invalid calendar dates", () => {
    expect(() => parseNormalizedBankFeedEvent({
      ...validEvent,
      transactions: [{ ...validEvent.transactions[0], amount: 100.1 }]
    })).toThrow(/decimal strings/);
    expect(() => parseNormalizedBankFeedEvent({
      ...validEvent,
      transactions: [{ ...validEvent.transactions[0], amount: "1.001" }]
    })).toThrow(/precision or format/);
    expect(() => parseNormalizedBankFeedEvent({
      ...validEvent,
      periodStart: "2026-02-30"
    })).toThrow(/calendar date/);
  });

  it("verifies HMAC signatures and rejects stale, malformed or modified payloads", async () => {
    const secret = "unit-test-bank-feed-secret";
    const raw = JSON.stringify(validEvent);
    const timestamp = 1_798_000_000;
    const header = await signedHeader(raw, secret, timestamp);
    expect(await verifyBankFeedSignature(raw, header, secret, timestamp)).toBe(true);
    expect(await verifyBankFeedSignature(raw + " ", header, secret, timestamp)).toBe(false);
    expect(await verifyBankFeedSignature(raw, header, secret, timestamp + 301)).toBe(false);
    expect(await verifyBankFeedSignature(raw, "t=bad,v1=bad", secret, timestamp)).toBe(false);
  });
});
