import { HttpError } from "./errors";

export interface ParsedBankMovement {
  rowNumber: number;
  bookingDate: string;
  reference: string;
  description: string;
  currency: string;
  amount: string;
  amountMinor: string;
}

export interface ParsedBankStatement {
  currency: string;
  rows: ParsedBankMovement[];
  periodStart: string;
  periodEnd: string;
  totalRows: number;
}

const CURRENCY_MINOR_DIGITS: Record<string, number> = {
  MXN: 2, USD: 2, CAD: 2, EUR: 2, GBP: 2, AUD: 2, NZD: 2, CHF: 2,
  JPY: 0, KRW: 0, CLP: 0, VND: 0,
  KWD: 3, BHD: 3, JOD: 3, OMR: 3, TND: 3
};

const DATE_ALIASES = ["fecha", "date", "booking date", "fecha operacion", "fecha de operacion", "fecha movimiento"];
const DESCRIPTION_ALIASES = ["descripcion", "concepto", "description", "detalle", "movimiento", "transaction details"];
const REFERENCE_ALIASES = ["referencia", "reference", "folio", "id operacion", "clave", "authorization", "autorizacion"];
const AMOUNT_ALIASES = ["importe", "amount", "monto", "importe operacion", "transaction amount"];
const DEBIT_ALIASES = ["cargo", "debit", "debito", "retiro", "withdrawal"];
const CREDIT_ALIASES = ["abono", "credit", "credito", "deposito", "deposit"];
const CURRENCY_ALIASES = ["moneda", "currency", "divisa"];

function normalizeHeader(value: string): string {
  return value.normalize("NFD").replace(/[\u0300-\u036f]/g, "")
    .trim().toLocaleLowerCase("es-MX").replace(/\s+/g, " ");
}

function inferDelimiter(line: string): string {
  let commas = 0;
  let semicolons = 0;
  let quoted = false;
  for (let i = 0; i < line.length; i++) {
    if (line[i] === '"') {
      if (quoted && line[i + 1] === '"') i++;
      else quoted = !quoted;
    } else if (!quoted && line[i] === ",") commas++;
    else if (!quoted && line[i] === ";") semicolons++;
  }
  return semicolons > commas ? ";" : ",";
}

function parseRows(content: string): string[][] {
  if (content.length > 2_000_000) throw new HttpError(413, "CSV_TOO_LARGE", "CSV files are limited to 2 MB.");
  if (!content.trim() || content.includes("\u0000")) throw new HttpError(400, "CSV_EMPTY_OR_INVALID", "The CSV file is empty or invalid.");
  const normalizedContent = content.replace(/^\uFEFF/, "");
  const firstLine = normalizedContent.split(/\r\n|\n|\r/, 1)[0] ?? "";
  const delimiter = inferDelimiter(firstLine);
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let quoted = false;

  for (let i = 0; i < normalizedContent.length; i++) {
    const char = normalizedContent[i]!;
    if (quoted) {
      if (char === '"' && normalizedContent[i + 1] === '"') {
        field += '"';
        i++;
      } else if (char === '"') {
        quoted = false;
      } else {
        field += char;
      }
      continue;
    }

    if (char === '"' && field.length === 0) {
      quoted = true;
    } else if (char === delimiter) {
      row.push(field);
      field = "";
    } else if (char === "\n" || char === "\r") {
      if (char === "\r" && normalizedContent[i + 1] === "\n") i++;
      row.push(field);
      if (row.some(value => value.trim() !== "")) rows.push(row);
      row = [];
      field = "";
      if (rows.length > 2001) throw new HttpError(413, "CSV_TOO_MANY_ROWS", "A CSV file may contain at most 2,000 movements.");
    } else {
      field += char;
    }
  }
  if (quoted) throw new HttpError(400, "CSV_UNCLOSED_QUOTE", "The CSV contains an unclosed quoted field.");
  row.push(field);
  if (row.some(value => value.trim() !== "")) rows.push(row);
  if (rows.length < 2) throw new HttpError(400, "CSV_NO_MOVEMENTS", "The CSV must contain a header and at least one movement.");
  if (rows.length > 2001) throw new HttpError(413, "CSV_TOO_MANY_ROWS", "A CSV file may contain at most 2,000 movements.");

  const width = rows[0]!.length;
  if (width < 2 || rows.some((current, index) => index > 0 && current.length !== width)) {
    throw new HttpError(400, "CSV_COLUMN_COUNT_MISMATCH", "Every CSV row must have the same number of columns.");
  }
  return rows;
}

function findColumn(headers: string[], aliases: string[], required: boolean, label: string): number {
  const aliasSet = new Set(aliases.map(normalizeHeader));
  const index = headers.findIndex(header => aliasSet.has(header));
  if (required && index < 0) {
    throw new HttpError(400, "CSV_COLUMN_REQUIRED", "The CSV needs a " + label + " column.");
  }
  return index;
}

function parseDate(value: string): string {
  const raw = value.trim();
  let year: number, month: number, day: number;
  let match = raw.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (match) {
    year = Number(match[1]); month = Number(match[2]); day = Number(match[3]);
  } else {
    match = raw.match(/^(\d{2})[/-](\d{2})[/-](\d{4})$/);
    if (!match) throw new HttpError(400, "CSV_DATE_INVALID", "Dates must use YYYY-MM-DD or DD/MM/YYYY.");
    day = Number(match[1]); month = Number(match[2]); year = Number(match[3]);
  }
  const date = new Date(Date.UTC(year, month - 1, day));
  if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) {
    throw new HttpError(400, "CSV_DATE_INVALID", "A movement contains an invalid calendar date.");
  }
  return year.toString().padStart(4, "0") + "-" + month.toString().padStart(2, "0") + "-" + day.toString().padStart(2, "0");
}

export function decimalToMinorUnits(value: string, currency: string): { decimal: string; minor: string } {
  const digits = CURRENCY_MINOR_DIGITS[currency];
  if (digits === undefined) throw new HttpError(400, "CURRENCY_SCALE_UNSUPPORTED", "Currency " + currency + " is not enabled for CSV reconciliation.");
  let raw = value.trim().replace(/[\s\u00a0$€£¥]/g, "");
  if (!raw) throw new HttpError(400, "CSV_AMOUNT_INVALID", "A movement amount is empty.");
  let negative = false;
  if (/^\(.*\)$/.test(raw)) { negative = true; raw = raw.slice(1, -1); }
  if (raw.startsWith("-")) { negative = !negative; raw = raw.slice(1); }
  else if (raw.startsWith("+")) raw = raw.slice(1);

  const comma = raw.lastIndexOf(",");
  const dot = raw.lastIndexOf(".");
  let normalized = raw;
  if (comma >= 0 && dot >= 0) {
    if (comma > dot) normalized = raw.replace(/\./g, "").replace(",", ".");
    else normalized = raw.replace(/,/g, "");
  } else if (comma >= 0) {
    const trailing = raw.length - comma - 1;
    if (trailing === digits && digits > 0) normalized = raw.replace(/\./g, "").replace(",", ".");
    else if (/^\d{1,3}(,\d{3})+$/.test(raw)) normalized = raw.replace(/,/g, "");
    else throw new HttpError(400, "CSV_AMOUNT_FORMAT_AMBIGUOUS", "A comma-only amount is ambiguous; use an explicit decimal convention.");
  }
  if (!/^\d+(?:\.\d+)?$/.test(normalized)) throw new HttpError(400, "CSV_AMOUNT_INVALID", "A movement contains an invalid amount.");
  const [wholeRaw, fractionalRaw = ""] = normalized.split(".");
  if (fractionalRaw.length > digits && !/^0*$/.test(fractionalRaw.slice(digits))) {
    throw new HttpError(400, "CSV_AMOUNT_PRECISION", "An amount has more decimal places than " + currency + " supports.");
  }
  const scaledFraction = fractionalRaw.slice(0, digits);
  const whole = BigInt(wholeRaw!);
  const fraction = BigInt((scaledFraction + "0".repeat(digits)).slice(0, digits) || "0");
  const factor = 10n ** BigInt(digits);
  let minor = whole * factor + fraction;
  if (negative) minor = -minor;
  const decimal = digits === 0
    ? (negative ? "-" : "") + whole.toString()
    : (negative ? "-" : "") + whole.toString() + "." + fraction.toString().padStart(digits, "0");
  return { decimal, minor: minor.toString() };
}

function cell(row: string[], column: number): string {
  return column < 0 ? "" : (row[column] ?? "").trim();
}

export function parseBankStatementCsv(content: string, defaultCurrency: string): ParsedBankStatement {
  const currencyFallback = defaultCurrency.trim().toUpperCase();
  const rows = parseRows(content);
  const headers = rows[0]!.map(normalizeHeader);
  if (new Set(headers).size !== headers.length) throw new HttpError(400, "CSV_DUPLICATE_HEADERS", "The CSV contains duplicate column names.");

  const dateColumn = findColumn(headers, DATE_ALIASES, true, "date");
  const descriptionColumn = findColumn(headers, DESCRIPTION_ALIASES, true, "description");
  const referenceColumn = findColumn(headers, REFERENCE_ALIASES, false, "reference");
  const amountColumn = findColumn(headers, AMOUNT_ALIASES, false, "amount");
  const debitColumn = findColumn(headers, DEBIT_ALIASES, false, "debit");
  const creditColumn = findColumn(headers, CREDIT_ALIASES, false, "credit");
  const currencyColumn = findColumn(headers, CURRENCY_ALIASES, false, "currency");

  if (amountColumn < 0 && debitColumn < 0 && creditColumn < 0) {
    throw new HttpError(400, "CSV_AMOUNT_COLUMNS_REQUIRED", "Provide an amount column or debit and credit columns.");
  }
  if (amountColumn < 0 && (debitColumn < 0 || creditColumn < 0)) {
    throw new HttpError(400, "CSV_DEBIT_CREDIT_PAIR_REQUIRED", "Both debit and credit columns are required when there is no signed amount column.");
  }
  if (!/^[A-Z]{3}$/.test(currencyFallback) || CURRENCY_MINOR_DIGITS[currencyFallback] === undefined) {
    throw new HttpError(400, "BANK_ACCOUNT_CURRENCY_UNSUPPORTED", "The bank account currency is not enabled for CSV reconciliation.");
  }

  const movements: ParsedBankMovement[] = [];
  for (let index = 1; index < rows.length; index++) {
    const current = rows[index]!;
    const currency = (cell(current, currencyColumn) || currencyFallback).toUpperCase();
    if (currency !== currencyFallback) throw new HttpError(400, "CSV_CURRENCY_MISMATCH", "Every movement must use the selected bank account currency.");
    const date = parseDate(cell(current, dateColumn));
    const description = cell(current, descriptionColumn);
    if (!description || description.length > 500) throw new HttpError(400, "CSV_DESCRIPTION_INVALID", "Movement descriptions must contain 1–500 characters.");
    let parsedAmount: { decimal: string; minor: string };
    if (amountColumn >= 0) {
      const value = cell(current, amountColumn);
      parsedAmount = decimalToMinorUnits(value, currency);
    } else {
      const debit = cell(current, debitColumn);
      const credit = cell(current, creditColumn);
      if (debit && credit) throw new HttpError(400, "CSV_DEBIT_CREDIT_CONFLICT", "A movement cannot contain both a debit and a credit amount.");
      if (!debit && !credit) throw new HttpError(400, "CSV_AMOUNT_INVALID", "A movement must contain a debit or credit amount.");
      const parsed = decimalToMinorUnits(debit || credit, currency);
      if (debit && parsed.minor.startsWith("-")) throw new HttpError(400, "CSV_DEBIT_SIGN_INVALID", "Debit columns must contain positive magnitudes.");
      if (credit && parsed.minor.startsWith("-")) throw new HttpError(400, "CSV_CREDIT_SIGN_INVALID", "Credit columns must contain positive magnitudes.");
      const signedMinor = debit ? -BigInt(parsed.minor) : BigInt(parsed.minor);
      const digits = CURRENCY_MINOR_DIGITS[currency]!;
      const absMinor = signedMinor < 0n ? -signedMinor : signedMinor;
      const factor = 10n ** BigInt(digits);
      const whole = absMinor / factor;
      const fraction = absMinor % factor;
      parsedAmount = {
        decimal: (signedMinor < 0n ? "-" : "") + (digits ? whole.toString() + "." + fraction.toString().padStart(digits, "0") : whole.toString()),
        minor: signedMinor.toString()
      };
    }
    if (parsedAmount.minor === "0") throw new HttpError(400, "CSV_ZERO_AMOUNT", "Zero-value bank movements are not accepted.");
    const reference = cell(current, referenceColumn);
    movements.push({
      rowNumber: index + 1,
      bookingDate: date,
      reference: reference || "__NO_REFERENCE_ROW_" + (index + 1),
      description,
      currency,
      amount: parsedAmount.decimal,
      amountMinor: parsedAmount.minor
    });
  }
  if (!movements.length) throw new HttpError(400, "CSV_NO_MOVEMENTS", "The CSV contains no bank movements.");
  const dates = movements.map(movement => movement.bookingDate).sort();
  return {
    currency: currencyFallback,
    rows: movements,
    periodStart: dates[0]!,
    periodEnd: dates[dates.length - 1]!,
    totalRows: movements.length
  };
}


export function validateStatementBalances(
  statement: ParsedBankStatement,
  openingBalanceValue: string,
  closingBalanceValue: string
): { openingBalance: string; closingBalance: string; movementTotal: string } {
  const opening = decimalToMinorUnits(openingBalanceValue, statement.currency);
  const closing = decimalToMinorUnits(closingBalanceValue, statement.currency);
  const movementTotalMinor = statement.rows.reduce((total, row) => total + BigInt(row.amountMinor), 0n);
  const expectedClosing = BigInt(opening.minor) + movementTotalMinor;
  if (expectedClosing !== BigInt(closing.minor)) {
    const factor = 10n ** BigInt(CURRENCY_MINOR_DIGITS[statement.currency]!);
    const difference = expectedClosing - BigInt(closing.minor);
    const absolute = difference < 0n ? -difference : difference;
    const whole = absolute / factor;
    const fraction = absolute % factor;
    const amount = (difference < 0n ? "-" : "") + whole.toString() +
      (CURRENCY_MINOR_DIGITS[statement.currency]!
        ? "." + fraction.toString().padStart(CURRENCY_MINOR_DIGITS[statement.currency]!, "0")
        : "");
    throw new HttpError(
      422,
      "STATEMENT_BALANCE_MISMATCH",
      "Opening balance plus imported movements does not equal closing balance. Difference: " + amount + " " + statement.currency + "."
    );
  }
  return {
    openingBalance: opening.decimal,
    closingBalance: closing.decimal,
    movementTotal: decimalToMinorUnits(amountAsDecimal(movementTotalMinor, statement.currency), statement.currency).decimal
  };
}

function amountAsDecimal(minorValue: bigint, currency: string): string {
  const digits = CURRENCY_MINOR_DIGITS[currency]!;
  const negative = minorValue < 0n;
  const absolute = negative ? -minorValue : minorValue;
  const factor = 10n ** BigInt(digits);
  const whole = absolute / factor;
  const fraction = absolute % factor;
  return (negative ? "-" : "") + whole.toString() +
    (digits ? "." + fraction.toString().padStart(digits, "0") : "");
}
