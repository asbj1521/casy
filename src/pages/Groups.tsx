import { useEffect } from "react";
import { Navigate, useParams } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";

import { groupsQuery } from "@/api/groups";
import GroupDetails from "@/components/groups/GroupDetails";
import GroupList from "@/components/groups/GroupList";
import InvitationsSection from "@/components/myEvents/InvitationsSection";
import { useSignedInUser } from "@/context/auth";
import { sheetAddress } from "@/lib/profileScreens";

/**
 * Your groups' addresses (/groups, /groups/:groupId): they open as screens in
 * the Profil sheet on the home page (#174, PhoneGroupsContent,
 * PhoneGroupContent).
 */
export default function Groups() {
  const { groupId } = useParams();
  return <Navigate to={sheetAddress(groupId ? `groups/${groupId}` : "groups")} replace />;
}

/** The phone's groups, in the Profil sheet (#174): invitations, then your groups. */
export function PhoneGroupsContent() {
  return (
    <>
      <InvitationsSection />
      {/* What members see is said once, on a group's own screen. */}
      <GroupList privacyNote={false} />
    </>
  );
}

/**
 * One group on a phone, in the Profil sheet (#174), opened from the list. One
 * that is gone (left or deleted, here or elsewhere) says so to the sheet
 * (`onGone`), which goes back to the list.
 */
export function PhoneGroupContent({ groupId, onGone }: { groupId: string; onGone: () => void }) {
  const youId = useSignedInUser().id;
  const { data: groups, isError } = useQuery(groupsQuery(youId));
  const index = groups ? groups.findIndex((g) => g.id === groupId) : -2;
  const gone = isError || index === -1;
  useEffect(() => {
    if (gone) onGone();
  }, [gone, onGone]);
  if (!groups || index < 0) return null; // the groups are almost always cached already
  return <GroupDetails group={groups[index]} index={index} youId={youId} layout="screen" />;
}
