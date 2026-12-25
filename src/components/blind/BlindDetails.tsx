import { useId, useState } from "react";
import { MapPin, Pencil } from "lucide-react";

import { editEventDetails, type SuggestedEvent } from "@/api/events";
import { FIELD } from "@/components/ui/field";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { useEventChange } from "@/hooks/useEventChange";
import { useT } from "@/i18n/lang";
import { MAX_PLACE_LENGTH } from "@/lib/scheduler";

/** The longest name the server keeps (`MAX_EVENT_TITLE_LENGTH` in _shared/events.ts). */
const MAX_TITLE_LENGTH = 60;

type What = "what" | "place";

/**
 * What you will do on a blind date, and where (#311): two rows anyone on it
 * may write, each in a small sheet of its own. Once written, that is the row,
 * over what it is.
 */
export default function BlindDetails({ event }: { event: SuggestedEvent }) {
  const t = useT();
  const field = useId();
  const [editing, setEditing] = useState<What>("what");
  const [open, setOpen] = useState(false);
  const [words, setWords] = useState("");
  const title = event.blind?.named ? event.title : "";
  const place = event.place ?? "";
  const save = useEventChange(() =>
    // The other one goes as it is: the server keeps what it is given.
    editEventDetails(event.id, {
      title: editing === "what" ? words.trim() : title,
      place: editing === "place" ? words.trim() : place,
      note: event.note ?? "",
    }),
  );
  const row = (what: What, label: string, Icon: typeof Pencil, written: string) => (
    <ListRow
      icon={Icon}
      label={written || label}
      detail={written ? label : undefined}
      chevron
      trailing={
        !written && <span className="shrink-0 text-[0.875rem] text-primary">{t.blind.add}</span>
      }
      onClick={() => {
        save.reset();
        setWords(written);
        setEditing(what);
        setOpen(true);
      }}
    />
  );
  const name = editing === "what" ? t.blind.what : t.blind.where;
  return (
    <>
      <ListGroup>
        {row("what", t.blind.what, Pencil, title)}
        {row("place", t.blind.where, MapPin, place)}
      </ListGroup>
      <Sheet
        open={open}
        onClose={() => setOpen(false)}
        title={name}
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
        <input
          id={field}
          type="text"
          value={words}
          maxLength={editing === "what" ? MAX_TITLE_LENGTH : MAX_PLACE_LENGTH}
          onChange={(e) => setWords(e.target.value)}
          aria-label={name}
          autoFocus
          className={FIELD}
        />
        {save.error && (
          <Notice tone="error" className="mt-3">
            {save.error.message}
          </Notice>
        )}
      </Sheet>
    </>
  );
}
