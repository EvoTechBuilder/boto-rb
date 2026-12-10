export interface Claims {
  sub: number;
  role: string;
}

// Reads the claims only to pick the screen. The API checks the signature on every request, so nothing trusts this.
export function readClaims(token: string): Claims | null {
  try {
    const [, payload = ""] = token.split(".");
    const claims = JSON.parse(atob(payload.replace(/-/g, "+").replace(/_/g, "/")));
    return typeof claims.sub === "number" && typeof claims.role === "string" ? claims : null;
  } catch {
    return null;
  }
}

// Renews a minute before the access token expires. The floor stops a very short lifetime from renewing in a tight loop.
export function renewDelayMs(expiresInSeconds: number): number {
  return Math.max((expiresInSeconds - 60) * 1000, 5_000);
}
