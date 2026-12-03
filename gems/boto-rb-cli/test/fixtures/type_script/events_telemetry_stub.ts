// Stands in for src/api/boto/telemetry.ts in the runtime test, which cannot load web-vitals.
export const recorded: { ref: string; op: string; status: number }[] = [];

export function traceHeaders(): { headers: Record<string, string>; trace?: unknown } {
  return { headers: {} };
}

export function recordCall(ref: string, op: string, status: number, _ms: number, _trace?: unknown): void {
  recorded.push({ ref, op, status });
}
