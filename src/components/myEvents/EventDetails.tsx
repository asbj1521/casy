import { useId, useState } from "react";
import { Map as MapIcon, MapPin, Pencil, StickyNote } from "lucide-react";

import { editEventDetails, type SuggestedEvent } from "@/api/events";
import { FIELD, TEXTAREA } from "@/components/ui/field";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { useEventChange } from "@/hooks/useEventChange";
import { useT } from "@/i18n/lang";
import { isIphoneBrowser } from "@/lib/appStore";
import { MAX_NOTE_LENGTH, MAX_PLACE_LENGTH } from "@/lib/scheduler";
import { runsEvent } from "@/lib/vote";

/** The longest name the server keeps (`MAX_EVENT_TITLE_LENGTH` in _shared/events.ts). */
const MAX_TITLE_LENGTH = 60;

type What = "what" | "place" | "note";

const LONGEST: Record<What, number> = {
  what: MAX_TITLE_LENGTH,
  place: MAX_PLACE_LENGTH,
  note: MAX_NOTE_LENGTH,
};

/** The place looked up in the phone's own maps. */
function openMaps(place: string) {
  const q = encodeURIComponent(place);
  const url = isIphoneBrowser()
    ? `https://maps.apple.com/?q=${q}`
    : `https://www.google.com/maps/search/?api=1&query=${q}`;
  window.open(url, "_blank", "noopener");
}

/**
 * Where an event is and a note about it (#340), for the event and not for one
 * of its dates: rows whoever runs it writes from the moment it is sent, each
 * in a small sheet of its own. Once written, that is the row, over what it
 * is. Everyone else reads what is written. A blind date (#311) has what they
 * will do as well, and no note, for anyone on it to write.
 */
export default function EventDetails({ event }: { event: SuggestedEvent }) {
  const t = useT();
  const field = useId();
  const [editing, setEditing] = useState<What>("place");
  const [open, setOpen] = useState(false);
  const [words, setWords] = useState("");
  const blind = event.blind !== undefined;
  const writes = blind || runsEvent(event);
  const written: Record<What, string> = {
    what: event.blind?.named ? event.title : "",
    place: event.place ?? "",
    note: event.note ?? "",
  };
  const names: Record<What, string> = {
    what: t.blind.what,
    place: t.blind.where,
    note: t.eventDetails.note,
  };
  const save = useEventChange(() => {
    // The others go as they are: the server keeps what it is given.
    const now = { ...written, [editing]: words.trim() };
    return editEventDetails(event.id, {
      ...(blind ? { title: now.what } : {}),
      place: now.place,
      note: now.note,
    });
  });
  const row = (what: What, Icon: typeof Pencil) =>
    (writes || written[what]) && (
      <ListRow
        icon={Icon}
        label={
          written[what] ? (
            <span className="whitespace-pre-line break-words">{written[what]}</span>
          ) : (
            names[what]
          )
        }
        detail={written[what] ? names[what] : undefined}
        chevron={writes}
        trailing={
          writes &&
          !written[what] && (
            <span className="shrink-0 text-[0.875rem] text-primary">{t.blind.add}</span>
          )
        }
        onClick={
          writes
            ? () => {
                save.reset();
                setWords(written[what]);
                setEditing(what);
                setOpen(true);
              }
            : undefined
        }
      />
    );
  if (!writes && !written.place && !written.note) return null;
  const shared = {
    value: words,
    maxLength: LONGEST[editing],
    "aria-label": names[editing],
    autoFocus: true,
  };
  return (
    <>
      <ListGroup>
        {blind && row("what", Pencil)}
        {row("place", MapPin)}
        {written.place && (
          <ListRow
            icon={MapIcon}
            label={t.eventDetails.openMaps}
            tone="primary"
            onClick={() => openMaps(written.place)}
          />
        )}
        {!blind && row("note", StickyNote)}
      </ListGroup>
      <Sheet
        open={open}
        onClose={() => setOpen(false)}
        title={names[editing]}
        closeLabel={t.common.cancel}
        busy={save.isPending}
        onSubmit={(e) => {
          e.preventDefault();
          save.mutate(undefined, { onSuccess: () => setOpen(false) });
        }}
        footer={
          <FlowButton type="submit" busy={save.isPending}>
            {t.common.save}
          </FlowButton>
        }
      >
        {editing === "note" ? (
          <textarea
            id={field}
            {...shared}
            rows={4}
            onChange={(e) => setWords(e.target.value)}
            className={TEXTAREA}
          />
        ) : (
          <input
            id={field}
            type="text"
            {...shared}
            onChange={(e) => setWords(e.target.value)}
            className={FIELD}
          />
        )}
        {save.error && (
          <Notice tone="error" className="mt-3">
            {save.error.message}
          </Notice>
        )}
      </Sheet>
    </>
  );
}
