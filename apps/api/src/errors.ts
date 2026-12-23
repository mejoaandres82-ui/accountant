export class HttpError extends Error {
  constructor(public readonly status: number, public readonly code: string, message: string) {
    super(message);
    this.name = "HttpError";
  }
}

export function errorResponse(error: unknown, traceId: string): Response {
  if (error instanceof HttpError) {
    return Response.json({ error: { code: error.code, message: error.message, traceId } }, { status: error.status });
  }
  // Never return DB diagnostics, tokens, stack traces, or internal identifiers.
  return Response.json({ error: { code: "INTERNAL_ERROR", message: "The request could not be completed.", traceId } }, { status: 500 });
}
