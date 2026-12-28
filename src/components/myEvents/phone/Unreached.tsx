import { Share } from "lucide-react";

import Avatar from "@/components/ui/Avatar";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import { eventTitle } from "@/i18n/eventTitle";
import { useLang, useT } from "@/i18n/lang";
import { nameList } from "@/lib/format";
import { shareLink } from "@/lib/share";
import type { VoteEvent } from "@/lib/vote";

/**
 * Who "Påmind" couldn't reach (#339: no app, or that notification switched off), and the
 * vote's link for the group's chat instead.
 */
export default function Unreached({ event, ids }: { event: VoteEvent; ids: string[] }) {
  const t = useT();
  const { lang } = useLang();
  const people = event.invitees.filter((i) => ids.includes(i.profileId));
  if (people.length === 0) return null;
  return (
    <ListGroup className="mt-4">
      <ListRow
        leading={
          <span aria-hidden className="flex -space-x-2.5">
            {people.slice(0, 3).map((p) => (
              <Avatar
                key={p.profileId}
                name={p.name}
                index={event.invitees.indexOf(p)}
                size="row"
                src={p.avatarUrl ?? undefined}
              />
            ))}
          </span>
        }
        label={t.remind.unreached(
          nameList(
            people.map((p) => p.name),
            lang,
          ),
        )}
      />
      <ListRow
        icon={Share}
        label={t.remind.sendLink}
        tone="primary"
        onClick={() =>
          void shareLink({
            title: eventTitle(event.title, t),
            text: t.remind.message(eventTitle(event.title, t)),
            url: `https://vifinderligeendag.dk/events/${event.id}/dates`,
          })
        }
      />
    </ListGroup>
  );
}
