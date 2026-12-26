import { useLocation, useNavigate } from "react-router-dom";

import AskFriendSheet from "@/components/groups/AskFriendSheet";
import FriendAnswerSheet from "@/components/groups/FriendAnswerSheet";
import FriendSheet from "@/components/groups/FriendSheet";
import TakeBackAsk from "@/components/groups/TakeBackAsk";
import type { usePersonSheets } from "@/hooks/usePersonSheets";
import { sheetAddress } from "@/lib/profileScreens";

/** The sheets a person opens (usePersonSheets), and where a yes to a group leads. */
export default function PersonSheets({ sheets }: { sheets: ReturnType<typeof usePersonSheets> }) {
  const navigate = useNavigate();
  const { state } = useLocation() as { state: { sheetDepth?: number } | null };
  const { opened, close } = sheets;
  if (!opened) return null;
  const { kind, person, open } = opened;
  const props = { person, open, onClose: close };
  const key = `${kind}:${person.profileId}`;
  if (kind === "friend") return <FriendSheet key={key} {...props} />;
  if (kind === "asked") return open && <TakeBackAsk key={key} person={person} onClose={close} />;
  if (kind === "ask") return <AskFriendSheet key={key} {...props} />;
  return (
    <FriendAnswerSheet
      key={key}
      {...props}
      // The group a yes put you in, one step further into the Profil sheet.
      onJoined={(groupId) =>
        void navigate(sheetAddress(`groups/${groupId}`), {
          state: { ...state, sheetDepth: (state?.sheetDepth ?? 0) + 1 },
        })
      }
    />
  );
}
