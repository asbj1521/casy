import { useQuery } from "@tanstack/react-query";

import { invitationsQuery } from "@/api/groups";
import Avatar from "@/components/ui/Avatar";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import { useSignedInUser } from "@/context/auth";
import { useT } from "@/i18n/lang";

/**
 * Invitations to groups, at the top of Groups: joining is the one thing here
 * that needs your yes before anyone sees your busy times, so a computer's card
 * says so. A phone's rows open the one invite page, which has it behind the ?.
 * Nothing at all when there are none.
 */
export default function InvitationsSection() {
  const t = useT();
  const userId = useSignedInUser().id;
  const { data: invitations = [] } = useQuery(invitationsQuery(userId));
  if (invitations.length === 0) return null;

  // A phone lists them; each opens the one invite page (#224).
  return (
    <ListGroup title={t.events.invitations}>
      {invitations.map((invitation, i) => (
        <ListRow
          key={invitation.groupId}
          to={`/invited/${invitation.groupId}`}
          leading={
            <Avatar name={invitation.groupName} index={i} size="row" src={invitation.pictureUrl} />
          }
          label={invitation.groupName}
          detail={[invitation.invitedBy, t.counts.members(invitation.memberCount)]
            .filter(Boolean)
            .join(" · ")}
        />
      ))}
    </ListGroup>
  );
}
