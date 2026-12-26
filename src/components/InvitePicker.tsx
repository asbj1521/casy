import { useId, useState } from "react";
import { Mail, Plus, X } from "lucide-react";

import type { Invitees } from "@/api/groups";
import { RowPill } from "@/components/groups/PeopleSearch";
import Avatar from "@/components/ui/Avatar";
import { FIELD } from "@/components/ui/field";
import GlassButton from "@/components/ui/GlassButton";
import { ListGroup, ListPickRow, ListRow } from "@/components/ui/ListGroup";
import { type EmailEntry } from "@/hooks/useEmailEntry";
import type { Invite } from "@/hooks/useInvite";
import type { Someone } from "@/hooks/usePeople";
import { useT } from "@/i18n/lang";
import { looksLikeEmail } from "@/lib/groups";

/** Folded (#227): this many show, with the rest behind "Vis alle". */
const FOLDED_TO = 4;

/** Somebody to tick; asked already, only said so; or, asking you, to answer first. */
export function PersonPick({
  person,
  index,
  invite,
}: {
  person: Someone;
  index: number;
  invite: Invite;
}) {
  const t = useT();
  const id = person.profileId;
  const picked = invite.invitees.profileIds.includes(id);
  const waiting = invite.waiting(id);
  const leading = <Avatar name={person.name} index={index} size="row" src={person.avatarUrl} />;
  const detail = person.groupNames?.length
    ? t.invite.from(person.groupNames.join(", "))
    : person.mutual
      ? t.friends.mutual(person.mutual)
      : undefined;
  if (invite.asksYou(id)) {
    return (
      <ListRow
        leading={leading}
        label={person.name}
        detail={detail}
        onClick={() => invite.answer(person)}
        trailing={<RowPill>{t.share.answer}</RowPill>}
      />
    );
  }
  return (
    <ListPickRow
      type="checkbox"
      checked={picked}
      disabled={!!waiting}
      onChange={() => invite.toggle(person)}
      leading={leading}
      label={person.name}
      detail={detail}
      value={waiting}
    />
  );
}

/** People to tick: the first few, and anyone picked, until asked for all. */
export function PeopleList({
  title,
  people,
  note,
  invite,
}: {
  title: string;
  people: Someone[];
  /** What happens to them, said once one is picked. */
  note: string;
  invite: Invite;
}) {
  const t = useT();
  const [all, setAll] = useState(false);
  if (people.length === 0) return null;
  const picked = (p: Someone) => invite.invitees.profileIds.includes(p.profileId);
  const shown = all ? people : people.filter((p, i) => i < FOLDED_TO || picked(p));
  return (
    <ListGroup title={title} footnote={people.some(picked) ? note : undefined}>
      {shown.map((p, i) => (
        <PersonPick key={p.profileId} person={p} index={i} invite={invite} />
      ))}
      {people.length > FOLDED_TO && (
        <ListRow
          tone="primary"
          label={all ? t.invite.showFewer : t.invite.showAll(people.length)}
          expanded={all}
          onClick={() => setAll(!all)}
        />
      )}
    </ListGroup>
  );
}

/** The row that opens the email field, and the addresses added, for inside a ListGroup. */
export function EmailRows({
  email,
  value,
  onChange,
}: {
  email: EmailEntry;
  value: Invitees;
  onChange: (value: Invitees) => void;
}) {
  const t = useT();
  return (
    <>
      <ListRow
        icon={Mail}
        label={t.invite.email}
        expanded={email.open}
        onClick={() => email.setOpen(!email.open)}
      />
      {value.emails.map((address) => (
        <ListRow
          key={address}
          icon={Mail}
          label={address}
          trailing={
            <button
              type="button"
              onClick={() =>
                onChange({ ...value, emails: value.emails.filter((e) => e !== address) })
              }
              aria-label={t.invite.removeEmail(address)}
              className="-mr-2 flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-muted-foreground transition hover:bg-secondary hover:text-foreground"
            >
              <X className="h-4 w-4" />
            </button>
          }
        />
      ))}
    </>
  );
}

/** The email field, once its row has opened it. */
export function EmailField({ email }: { email: EmailEntry }) {
  const t = useT();
  const emailId = useId();
  if (!email.open) return null;
  return (
    <div className="mt-3">
      <div className="flex items-center gap-2">
        <input
          id={emailId}
          type="email"
          inputMode="email"
          autoComplete="off"
          autoFocus
          value={email.draft}
          onChange={(e) => email.setDraft(e.target.value)}
          onKeyDown={email.onKey}
          onBlur={() => looksLikeEmail(email.draft) && email.add()}
          placeholder={t.invite.emailPlaceholder}
          aria-label={t.invite.email}
          aria-invalid={!!email.error}
          className={`${FIELD} min-w-0 flex-1`}
        />
        <GlassButton
          size="sm"
          icon={Plus}
          onClick={email.add}
          disabled={!email.draft.trim()}
          className="h-12 shrink-0"
        >
          {t.invite.addEmail}
        </GlassButton>
      </div>
      {email.error && <p className="mt-1.5 px-1 text-xs text-red-700">{email.error}</p>}
      <p className="mt-1.5 px-4 text-xs text-muted-foreground">{t.invite.emailHelp}</p>
    </div>
  );
}
