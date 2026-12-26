import { BookUser, Loader2 } from "lucide-react";

import FriendAnswerSheet from "@/components/groups/FriendAnswerSheet";
import { LinkOutcome, LinkRows } from "@/components/groups/LinkRows";
import { PeopleFound, SearchField } from "@/components/groups/PeopleSearch";
import { EmailField, EmailRows, PeopleList, PersonPick } from "@/components/InvitePicker";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useEmailEntry } from "@/hooks/useEmailEntry";
import type { Invite } from "@/hooks/useInvite";
import { usePeopleSearch } from "@/hooks/usePeopleSearch";
import { useT } from "@/i18n/lang";
import { inviteExpiryLabel } from "@/lib/groups";
import { isNativeApp } from "@/lib/nativeApp";

/**
 * What an Invite sheet holds (#153, #334): a field that finds anyone by name, your friends,
 * who are in the group at once, and the others from your groups, who are asked; both folded
 * past a few (#227). Then the ways for whoever isn't here: the contacts (in the app), email
 * and a link or its QR code. Its main button is the sheet's (InviteDialog, NewGroupDialog).
 */
export default function InviteBody({ invite }: { invite: Invite }) {
  const t = useT();
  const { group, link, contacts, showQr, setShowQr } = invite;
  const email = useEmailEntry(invite.invitees, invite.setInvitees);
  const search = usePeopleSearch();

  const contactRow = (
    <ListRow
      icon={BookUser}
      tone="primary"
      label={t.invite.fromContacts}
      value={contacts.isPending ? <Loader2 className="h-4 w-4 animate-spin" /> : undefined}
      onClick={() => contacts.mutate()}
    />
  );
  const contactNotes = (
    <>
      {contacts.data === "sent" && (
        <Notice tone="success" className="mt-2">
          {t.invite.texted}
        </Notice>
      )}
      {(contacts.data === "failed" || contacts.isError) && (
        <Notice tone="error" className="mt-2">
          {t.invite.textFailed}
        </Notice>
      )}
    </>
  );
  const linkRows = (
    <LinkRows
      onUsed={invite.linkUsed}
      link={link}
      canShare={invite.canShare}
      shareTitle={t.invite.shareTitle(group.name)}
      message={invite.message}
      showQr={showQr}
      setShowQr={setShowQr}
    />
  );
  const linkOutcome = (
    <LinkOutcome
      link={link}
      showQr={showQr}
      qrLabel={t.invite.qrLabel(group.name)}
      qrHelp={t.invite.qrHelp}
    />
  );
  const sentNotices = (
    <>
      {invite.sentNote && (
        <Notice tone="success" className="mb-4">
          {t.invite[invite.sentNote]}
        </Notice>
      )}
      {invite.send.isError && (
        <Notice tone="error" className="mb-4">
          {invite.send.error.message}
        </Notice>
      )}
    </>
  );

  return (
    <>
      {sentNotices}
      <SearchField search={search} />
      {search.isOn ? (
        <PeopleFound search={search} except={invite.inside}>
          {(p, i) => <PersonPick key={p.profileId} person={p} index={i} invite={invite} />}
        </PeopleFound>
      ) : (
        <>
          <PeopleList
            title={t.groupsPage.yourFriends}
            people={invite.friends}
            note={t.invite.friendsJoin}
            invite={invite}
          />
          <PeopleList
            title={t.invite.others}
            people={invite.others}
            note={t.invite.othersAsked}
            invite={invite}
          />
        </>
      )}
      <ListGroup title={t.invite.orLink}>
        {isNativeApp && contactRow}
        <EmailRows email={email} value={invite.invitees} onChange={invite.setInvitees} />
        {linkRows}
      </ListGroup>
      {isNativeApp && contactNotes}
      <EmailField email={email} />
      {link.data && (
        <p className="mt-1.5 px-4 text-xs text-muted-foreground">
          {t.invite.linkHelp(inviteExpiryLabel(link.data.expiresAt, t.inviteExpiry))}
        </p>
      )}
      {linkOutcome}
    </>
  );
}

/**
 * The answer to someone in the list who has asked you, over the invite. Beside its sheet, never
 * in it: that one is a form, and a press in here must not send the picks.
 */
export function InviteAnswer({ invite }: { invite: Invite }) {
  if (!invite.answering) return null;
  const { person, open } = invite.answering;
  return (
    <FriendAnswerSheet
      key={person.profileId}
      person={person}
      open={open}
      onClose={invite.closeAnswer}
    />
  );
}

/** The Invite's main button, for the sheet's footer: only once someone is picked. */
export function SendButton({ invite }: { invite: Invite }) {
  const t = useT();
  return invite.count > 0 ? (
    <FlowButton type="submit" busy={invite.send.isPending}>
      {invite.onlyFriends ? t.invite.addFriends(invite.count) : t.invite.send(invite.count)}
    </FlowButton>
  ) : null;
}
