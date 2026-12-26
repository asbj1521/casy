import { useState, type FormEvent } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";

import {
  createInvite,
  groupsQueryKey,
  inviteMembers,
  type Invitees,
  friendsQueryKey,
} from "@/api/groups";
import { type Someone, usePeople } from "@/hooks/usePeople";
import { rememberInviteSent } from "@/lib/groupNudge";
import { useT } from "@/i18n/lang";
import { inviteFromContacts } from "@/lib/contactInvite";
import { knownPeople } from "@/lib/groups";
import { isNativeApp } from "@/lib/nativeApp";
import { askForPush } from "@/lib/pushAsk";

const NOBODY: Invitees = { profileIds: [], emails: [] };

/**
 * Bringing people into a group (#153): its sheet's body (InviteBody) and its
 * main button share this. Friends are ticked and in it at once (#334); anyone
 * else, from your groups or found by name, gets a friend request with the group
 * along. For whoever isn't here: an email, a link anyone holding it can join by
 * (also as a QR code, #150), and in the app the contacts, texted the link (#149).
 */
export function useInvite(
  group: { id: string; name: string },
  /** Once the picks are sent, for a sheet that ends there (a new group on a phone, #227). */
  onSent?: () => void,
) {
  const t = useT();
  const { userId, groups = [], friends, share } = usePeople();
  const queryClient = useQueryClient();
  const [invitees, setInvitees] = useState<Invitees>(NOBODY);
  // Those ticked, as they were shown: one found by name is on no list once the search is over.
  const [ticked, setTicked] = useState<Someone[]>([]);
  // Whoever is being answered, over this sheet (InviteAnswer).
  const [answering, setAnswering] = useState<{ person: Someone; open: boolean } | null>(null);
  // What the last send said, kept after the picks are cleared.
  const [sentNote, setSentNote] = useState<"added" | "sent" | "sentWithEmail" | null>(null);
  const count = invitees.profileIds.length + invitees.emails.length;

  const send = useMutation({
    mutationFn: () => inviteMembers(group.id, invitees),
    // The answer marks the people as invited in your groups, so the list
    // shows them so once the picks are cleared.
    onSuccess: (data) => {
      queryClient.setQueryData(groupsQueryKey(userId), data.groups);
      rememberInviteSent(userId, group.id);
      // Some were asked to be friends, and now wait.
      void queryClient.invalidateQueries({ queryKey: friendsQueryKey(userId) });
      // A friend who left it before is asked instead, so what is said goes by who is in it now.
      const members = data.groups.find((g) => g.id === group.id)?.members ?? [];
      const allIn = invitees.profileIds.every((id) => members.some((m) => m.profileId === id));
      setSentNote(invitees.emails.length > 0 ? "sentWithEmail" : allIn ? "added" : "sent");
      setInvitees(NOBODY);
      // Waiting for their answers: the moment to offer notifications (#139).
      askForPush("joined");
      onSent?.();
    },
  });
  // A fresh link every time: only a fingerprint of each is stored (see the
  // groups function), so an earlier one can't be shown again.
  const link = useMutation({ mutationFn: () => createInvite(group.id) });
  const [showQr, setShowQr] = useState(false);
  const message = t.invite.message(group.name);
  // Contacts picked, the link made here if there is none yet, and Messages
  // opened with them; a phone that can't text gets the share sheet instead.
  const contacts = useMutation({
    mutationFn: async () => {
      const url = (link.data ?? (await link.mutateAsync())).url;
      return await inviteFromContacts(url, {
        message,
        shareTitle: t.invite.shareTitle(group.name),
      });
    },
    onSuccess: (result) => {
      if (result === "sent" || result === "shared") rememberInviteSent(userId, group.id);
    },
  });

  const now = groups.find((g) => g.id === group.id);
  const people = knownPeople(groups, group.id, friends);
  const isFriend = (id: string) => share(id) === "on";
  const listed = new Set(people.map((p) => p.profileId));
  const strangers = ticked.filter(
    (p) => invitees.profileIds.includes(p.profileId) && !listed.has(p.profileId),
  );
  const change = (value: Invitees) => {
    setInvitees(value);
    setSentNote(null);
  };

  return {
    group,
    /**
     * Your friends, who are put in it at once, and the others, who are asked (#334): those you
     * know, and anyone ticked in the search.
     */
    friends: people.filter((p) => isFriend(p.profileId)),
    others: [...strangers, ...people.filter((p) => !isFriend(p.profileId))],
    /** Who is in it already. */
    inside: new Set(now?.members.map((m) => m.profileId)),
    /** Asked already, so there is nothing to pick. */
    waiting: (id: string) =>
      now?.invited.includes(id)
        ? t.invite.invited
        : share(id) === "asked"
          ? t.share.asked
          : undefined,
    /** They have asked you, so they are answered, never ticked: that would be a yes unsaid. */
    asksYou: (id: string) => share(id) === "asks",
    answer: (person: Someone) => setAnswering({ person, open: true }),
    answering,
    closeAnswer: () => setAnswering((a) => a && { ...a, open: false }),
    /** Only friends picked: they are put in it, and nobody has to say yes. */
    onlyFriends: invitees.emails.length === 0 && invitees.profileIds.every(isFriend),
    invitees,
    setInvitees: change,
    toggle: (person: Someone) => {
      const id = person.profileId;
      const picked = invitees.profileIds.includes(id);
      setTicked([...ticked.filter((p) => p.profileId !== id), ...(picked ? [] : [person])]);
      change({
        ...invitees,
        profileIds: picked
          ? invitees.profileIds.filter((other) => other !== id)
          : [...invitees.profileIds, id],
      });
    },
    count,
    send,
    /** Enter in a field, or the sheet's main button, sends the picks. */
    submit: (e: FormEvent<HTMLFormElement>) => {
      e.preventDefault();
      if (count > 0) send.mutate();
    },
    sentNote,
    link,
    /** The link was copied, shared or its QR code shown. */
    linkUsed: () => rememberInviteSent(userId, group.id),
    contacts,
    showQr,
    setShowQr,
    canShare: isNativeApp || typeof navigator.share === "function",
    message,
  };
}

export type Invite = ReturnType<typeof useInvite>;
