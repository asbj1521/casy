import { readStored, writeStored } from "@/lib/storage";

/**
 * A yes to a friend link said before there was an account (#226, #306), kept in this
 * browser until the sign-up is over. Never in the address: friends see when each other is
 * busy, and an address is something anyone can write and send.
 */
const KEY = "casy-friend-yes";
const KEPT_MS = 24 * 60 * 60 * 1000;

export function keepFriendYes(token: string, now = Date.now()): void {
  writeStored(KEY, JSON.stringify({ token, at: now }));
}

/** Whether a yes was said to this link here, once: read, it is forgotten. */
export function takeFriendYes(token: string, now = Date.now()): boolean {
  const raw = readStored(KEY);
  if (raw === null) return false;
  writeStored(KEY, null);
  try {
    const kept = JSON.parse(raw) as { token?: unknown; at?: unknown };
    return kept.token === token && typeof kept.at === "number" && now - kept.at <= KEPT_MS;
  } catch {
    return false;
  }
}
