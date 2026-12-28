import { useState } from "react";
import { UserPlus } from "lucide-react";

import { askInto, type SuggestedEvent } from "@/api/events";
import type { GroupMember } from "@/api/groups";
import Avatar from "@/components/ui/Avatar";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListPickRow, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { useEventChange } from "@/hooks/useEventChange";
import { useT } from "@/i18n/lang";

/**
 * "1 i gruppen er ikke med" on an event whose date is set (#342), a row in its last group:
 * a sheet to pick them, all ticked, and ask them. They are on it once they say yes.
 */
export default function AskMore({
  event,
  missing,
}: {
  event: SuggestedEvent;
  missing: GroupMember[];
}) {
  const t = useT();
  const [picking, setPicking] = useState(false);
  const [picked, setPicked] = useState<string[]>([]);
  const ask = useEventChange(() => askInto(event.id, picked));
  const toggle = (id: string) =>
    setPicked((now) => (now.includes(id) ? now.filter((p) => p !== id) : [...now, id]));
  return (
    <>
      {missing.length > 0 && (
        <ListRow
          icon={UserPlus}
          label={t.searchAgain.missing(missing.length)}
          chevron
          onClick={() => {
            ask.reset();
            setPicked(missing.map((m) => m.profileId));
            setPicking(true);
          }}
        />
      )}
      <Sheet
        open={picking}
        onClose={() => setPicking(false)}
        title={t.joining.pickTitle}
        closeLabel={t.common.cancel}
        busy={ask.isPending}
        footer={
          <FlowButton
            onClick={() => ask.mutate(undefined, { onSuccess: () => setPicking(false) })}
            busy={ask.isPending}
            disabled={picked.length === 0}
          >
            {t.joining.ask}
          </FlowButton>
        }
      >
        <ListGroup className="mt-0">
          {missing.map((m, i) => (
            <ListPickRow
              key={m.profileId}
              type="checkbox"
              checked={picked.includes(m.profileId)}
              onChange={() => toggle(m.profileId)}
              leading={<Avatar name={m.name} index={i} size="row" src={m.avatarUrl ?? undefined} />}
              label={m.name}
            />
          ))}
        </ListGroup>
        {ask.error && (
          <Notice tone="error" className="mt-3">
            {ask.error.message}
          </Notice>
        )}
      </Sheet>
    </>
  );
}
