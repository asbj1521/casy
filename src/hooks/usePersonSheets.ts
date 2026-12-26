import { useState } from "react";

import { type Someone, usePeople } from "@/hooks/usePeople";

type Opened = { kind: "friend" | "ask" | "asked" | "answer"; person: Someone; open: boolean };

/**
 * What pressing somebody opens (#334): who they are once you are friends, else the question
 * between you, your own to take back. Which it was stays while its sheet slides away.
 */
export function usePersonSheets() {
  const { share } = usePeople();
  const [opened, setOpened] = useState<Opened | null>(null);
  return {
    opened,
    open: (person: Someone) => {
      const now = share(person.profileId);
      const kind =
        now === "on" ? "friend" : now === "asks" ? "answer" : now === "asked" ? "asked" : "ask";
      setOpened({ kind, person, open: true });
    },
    close: () => setOpened((o) => o && { ...o, open: false }),
  };
}
