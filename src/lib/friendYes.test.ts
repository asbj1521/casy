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

  it("is carried out once, as it was said", () => {
    keepFriendYes("abc", true, NOW);
    expect(takeFriendYes("abc", NOW + HOUR)).toEqual({ share: true });
    expect(takeFriendYes("abc", NOW + HOUR)).toBeNull();
    keepFriendYes("abc", false, NOW);
    expect(takeFriendYes("abc", NOW)).toEqual({ share: false });
  });

  it("never counts for another link, or a day later", () => {
    keepFriendYes("abc", true, NOW);
    expect(takeFriendYes("xyz", NOW)).toBeNull();
    keepFriendYes("abc", true, NOW);
    expect(takeFriendYes("abc", NOW + 25 * HOUR)).toBeNull();
  });

  it("is nothing when what is kept can't be read", () => {
    localStorage.setItem("casy-friend-yes", "{nope");
    expect(takeFriendYes("abc", NOW)).toBeNull();
  });
});
