import { describe, expect, it } from "vitest";
import { parseNodaltraAgroEvent } from "../src/agro-integration";

const valid = {
  sourceTenantId: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
  externalEventId: "f21dc7dd-54ae-4d27-9c9c-923e5fe0c84d",
  eventType: "agro.marketplace_settlement_issued",
  occurredAt: "2026-12-23T14:20:00.000Z",
  description: "Liquidación de pedido B2B",
  transaction: { date: "2026-12-23", currencyCode: "MXN", amountMxn: "12500.50" },
  metadata: { sourceRecordType: "marketplace_settlement", sourceRecordId: "settlement-123", grossAmountMxn: "13000.00" }
};

describe("NODALTRA Agro inbound accounting events", () => {
  it("accepts supported MXN event snapshots without mutating the source data", () => {
    expect(parseNodaltraAgroEvent(valid)).toMatchObject({
      sourceTenantId: valid.sourceTenantId,
      externalEventId: valid.externalEventId,
      eventType: valid.eventType,
      transaction: { date: "2026-12-23", currencyCode: "MXN", amountMxn: "12500.50" }
    });
  });

  it("rejects unsupported event types and untrusted tenant identifiers", () => {
    expect(() => parseNodaltraAgroEvent({ ...valid, eventType: "tax.return.file" }))
      .toThrowError(expect.objectContaining({ code: "UNSUPPORTED_AGRO_EVENT" }));
    expect(() => parseNodaltraAgroEvent({ ...valid, sourceTenantId: "not-a-uuid" }))
      .toThrowError(expect.objectContaining({ code: "INVALID_SOURCE_TENANT" }));
  });

  it("rejects non-MXN currency, zero/negative amounts and invalid accounting dates", () => {
    expect(() => parseNodaltraAgroEvent({ ...valid, transaction: { ...valid.transaction, currencyCode: "USD" } }))
      .toThrowError(expect.objectContaining({ code: "UNSUPPORTED_CURRENCY" }));
    expect(() => parseNodaltraAgroEvent({ ...valid, transaction: { ...valid.transaction, amountMxn: "0" } }))
      .toThrowError(expect.objectContaining({ code: "INVALID_TRANSACTION_AMOUNT" }));
    expect(() => parseNodaltraAgroEvent({ ...valid, transaction: { ...valid.transaction, amountMxn: "-1" } }))
      .toThrowError(expect.objectContaining({ code: "INVALID_TRANSACTION_AMOUNT" }));
    expect(() => parseNodaltraAgroEvent({ ...valid, transaction: { ...valid.transaction, date: "2026-02-31" } }))
      .toThrowError(expect.objectContaining({ code: "INVALID_TRANSACTION_DATE" }));
  });

  it("bounds the external event identifier and payload size", () => {
    expect(() => parseNodaltraAgroEvent({ ...valid, externalEventId: "x".repeat(129) }))
      .toThrowError(expect.objectContaining({ code: "INVALID_EXTERNAL_EVENT_ID" }));
    expect(() => parseNodaltraAgroEvent({ ...valid, metadata: { body: "x".repeat(12_100) } }))
      .toThrowError(expect.objectContaining({ code: "EVENT_METADATA_TOO_LARGE" }));
  });
});
