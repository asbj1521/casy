import { describe, expect, it } from "vitest";

import { readyProvider } from "@/lib/calendarPrompt";

describe("readyProvider", () => {
  it("reads a real provider from the address", () => {
    expect(readyProvider(new URLSearchParams("connect=apple"))).toBe("apple");
    expect(readyProvider(new URLSearchParams("connect=ics"))).toBe("ics");
  });

  it("ignores anything else", () => {
    expect(readyProvider(new URLSearchParams(""))).toBe(null);
    expect(readyProvider(new URLSearchParams("connect=yahoo"))).toBe(null);
  });
});
