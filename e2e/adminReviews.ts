/**
 * Made-up reports for admin mode (#142), so the app's
 * UI tests (`{ reviews: true }` on the fake server's reset) and the Swift
 * decoders' answers read the same ones. Never anything real: the repo is public.
 */
import type { AdminReport } from "@/api/admin";

import { NOW, type World } from "./world";

export function addReviews(w: World) {
  const reports: AdminReport[] = [
    {
      id: "r-1",
      kind: "group",
      reason: "spam",
      note: "Reklamer hele tiden",
      content: { groupName: "Gratis gaver", groupDescription: "Klik her" },
      pictureUrl: null,
      groupId: "g-badminton",
      createdAt: NOW,
    },
    {
      id: "r-2",
      kind: "member",
      reason: "offensive",
      note: null,
      content: { groupName: "Fredagsbar", memberName: "Kim", memberId: "p-kim" },
      pictureUrl: "https://example.com/kim.jpg",
      groupId: "g-badminton",
      createdAt: NOW,
    },
  ];
  w.reports = reports;
}
