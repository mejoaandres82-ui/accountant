import { describe, expect, it } from "vitest";
import { decimalToMinorUnits, parseBankStatementCsv, validateStatementBalances } from "../src/bank-statement-csv";

describe("bank statement CSV parsing", () => {
  it("parses Mexican debit and credit columns with signed centavos", () => {
    const csv = [
      "Fecha,Concepto,Referencia,Cargo,Abono,Moneda",
      "2026-12-03,Compra de insumos,OP-100,\"1,234.50\",,MXN",
      "04/12/2026,Depósito cliente,OP-101,,500.00,MXN"
    ].join("\n");
    const result = parseBankStatementCsv(csv, "MXN");
    expect(result.totalRows).toBe(2);
    expect(result.periodStart).toBe("2026-12-03");
    expect(result.periodEnd).toBe("2026-12-04");
    expect(result.rows[0]).toMatchObject({ reference: "OP-100", amount: "-1234.50", amountMinor: "-123450" });
    expect(result.rows[1]).toMatchObject({ reference: "OP-101", amount: "500.00", amountMinor: "50000" });
  });

  it("supports semicolon-delimited files, quoted descriptions and signed amount columns", () => {
    const csv = [
      "Fecha;Descripción;Referencia;Importe;Moneda",
      '05/12/2026;"Pago, transferencia";TR-99;-45,80;MXN'
    ].join("\r\n");
    const result = parseBankStatementCsv(csv, "MXN");
    expect(result.rows[0]).toMatchObject({
      description: "Pago, transferencia",
      reference: "TR-99",
      amount: "-45.80",
      amountMinor: "-4580"
    });
  });

  it("supports comma decimal formatting and account-currency fallback", () => {
    const csv = [
      "Date,Description,Reference,Amount",
      "2026-12-08,Deposit,REF-9,\"1.234,56\""
    ].join("\n");
    const result = parseBankStatementCsv(csv, "EUR");
    expect(result.currency).toBe("EUR");
    expect(result.rows[0]?.amount).toBe("1234.56");
    expect(result.rows[0]?.amountMinor).toBe("123456");
  });

  it("accepts a UTF-8 BOM before the header", () => {
    const csv = "\uFEFFFecha,Concepto,Importe\n2026-12-01,Comision,25.00";
    const result = parseBankStatementCsv(csv, "MXN");
    expect(result.rows[0]?.amountMinor).toBe("-2500");
  });

  it("gives unreferenced movements unique non-matchable references", () => {
    const csv = [
      "Fecha,Descripcion,Importe",
      "2026-12-01,Comision,25.00",
      "2026-12-02,Comision,25.00"
    ].join("\n");
    const result = parseBankStatementCsv(csv, "MXN");
    expect(result.rows[0]?.reference).not.toBe(result.rows[1]?.reference);
    expect(result.rows[0]?.reference).toContain("__NO_REFERENCE_ROW_");
  });

  it("does not silently round amounts beyond the currency minor-unit scale", () => {
    expect(() => decimalToMinorUnits("1.234", "MXN")).toThrow();
    expect(decimalToMinorUnits("-1.230000", "MXN").minor).toBe("-123");
  });

  it("rejects mismatched currencies, malformed dates, zero amounts and duplicate headers", () => {
    expect(() => parseBankStatementCsv("Fecha,Concepto,Importe,Moneda\n2026-12-01,Compra,1.00,USD", "MXN")).toThrow();
    expect(() => parseBankStatementCsv("Fecha,Concepto,Importe\n31/02/2026,Compra,1.00", "MXN")).toThrow();
    expect(() => parseBankStatementCsv("Fecha,Concepto,Importe\n2026-12-01,Compra,0", "MXN")).toThrow();
    expect(() => parseBankStatementCsv("Fecha,Fecha,Importe\n2026-12-01,2026-12-01,1.00", "MXN")).toThrow();
  });

  it("rejects unclosed quoted fields and inconsistent column counts", () => {
    expect(() => parseBankStatementCsv('Fecha,Concepto,Importe\n2026-12-01,"Compra,1.00', "MXN")).toThrow();
    expect(() => parseBankStatementCsv("Fecha,Concepto,Importe\n2026-12-01,Compra", "MXN")).toThrow();
  });

  it("requires opening balance plus movement total to equal the closing balance", () => {
    const csv = [
      "Fecha,Concepto,Referencia,Cargo,Abono",
      "2026-12-01,Compra,REF-1,50.00,",
      "2026-12-02,Depósito,REF-2,,25.00"
    ].join("\n");
    const statement = parseBankStatementCsv(csv, "MXN");
    expect(validateStatementBalances(statement, "1000.00", "975.00")).toEqual({
      openingBalance: "1000.00",
      closingBalance: "975.00",
      movementTotal: "-25.00"
    });
    expect(() => validateStatementBalances(statement, "1000.00", "1000.00")).toThrow(/does not equal closing balance/);
  });

});
