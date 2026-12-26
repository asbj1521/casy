import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { keepFriendYes, takeFriendYes } from "@/lib/friendYes";

const NOW = Date.parse("2026-10-07T08:00:00Z");
const HOUR = 60 * 60 * 1000;

describe("a yes said before there was an account", () => {
  beforeEach(() => {
    const kept = new Map<string, string>();
    vi.stubGlobal("localStorage", {
      getItem: (k: string) => kept.get(k) ?? null,
      setItem: (k: string, v: string) => void kept.set(k, v),
      removeItem: (k: string) => void kept.delete(k),
    });
  });
  afterEach(() => vi.unstubAllGlobals());

  it("is carried out once", () => {
    keepFriendYes("abc", NOW);
    expect(takeFriendYes("abc", NOW + HOUR)).toBe(true);
    expect(takeFriendYes("abc", NOW + HOUR)).toBe(false);
  });

  it("never counts for another link, or a day later", () => {
    keepFriendYes("abc", NOW);
    expect(takeFriendYes("xyz", NOW)).toBe(false);
    keepFriendYes("abc", NOW);
    expect(takeFriendYes("abc", NOW + 25 * HOUR)).toBe(false);
  });

  it("is nothing when what is kept can't be read", () => {
    localStorage.setItem("casy-friend-yes", "{nope");
    expect(takeFriendYes("abc", NOW)).toBe(false);
  });
});
