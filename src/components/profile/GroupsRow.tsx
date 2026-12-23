import { useQuery } from "@tanstack/react-query";
import { Users } from "lucide-react";

import { invitationsQuery } from "@/api/groups";
import { ListRow } from "@/components/ui/ListGroup";
import WaitingCount from "@/components/ui/WaitingCount";
import { useSignedInUser } from "@/context/auth";
import { useT } from "@/i18n/lang";

/**
 * The phone's way into Your groups: a row of the profile (the home page has
 * no Groups button), with the number of invitations waiting for an answer,
 * the same count the home page's profile button carries.
 */
export default function GroupsRow() {
  const t = useT();
  const youId = useSignedInUser().id;
  const { data: invitations } = useQuery(invitationsQuery(youId));
  return (
    <ListRow
      to="/groups"
      icon={Users}
      label={t.groupsPage.title}
      value={<WaitingCount count={invitations?.length ?? 0} />}
    />
  );
}
