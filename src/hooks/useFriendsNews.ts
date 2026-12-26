import { useState } from "react";
import { useQuery } from "@tanstack/react-query";

import { whoAmIQuery } from "@/api/groups";
import { useSignedInUser } from "@/context/auth";

/** When this page load began: an older answer is the copy remembered from an earlier visit. */
const LOADED_AT = Date.now();

/** Who has been told, or put it off after a failure, since the page was opened. */
const seen = new Set<string>();

/**
 * Whether you have yet to be told that people find each other by name (#334): until then
 * nobody new finds you, and you see it on the home page before anything else is asked.
 */
export function useFriendsNews() {
  const userId = useSignedInUser().id;
  const { data: whoAmI, dataUpdatedAt } = useQuery(whoAmIQuery(userId));
  const [done, setDone] = useState(() => seen.has(userId));
  return {
    whoAmI,
    due: !done && dataUpdatedAt >= LOADED_AT && whoAmI?.findable === false,
    /** Shown on this visit: the next question waits for another one. */
    done,
    finish: () => {
      seen.add(userId);
      setDone(true);
    },
  };
}
