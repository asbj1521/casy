import { useQuery } from "@tanstack/react-query";
import { Contact } from "lucide-react";

import { friendsQuery, shareAsks } from "@/api/groups";
import { ListRow } from "@/components/ui/ListGroup";
import WaitingCount from "@/components/ui/WaitingCount";
import { useSignedInUser } from "@/context/auth";
import { useT } from "@/i18n/lang";

/** Venner in the profile, with how many friends ask to share calendars (#306). */
export default function FriendsRow() {
  const t = useT();
  const { data: friends } = useQuery(friendsQuery(useSignedInUser().id));
  return (
    <ListRow
      to="/profile/friends"
      icon={Contact}
      label={t.friends.screenTitle}
      value={<WaitingCount count={shareAsks(friends)} />}
    />
  );
}
