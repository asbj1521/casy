import { useId, useState } from "react";
import { Hourglass, Loader2 } from "lucide-react";

import { setVoteDeadline, settleVote } from "@/api/events";
import AnchoredPanel from "@/components/ui/AnchoredPanel";
import ConfirmPanel from "@/components/ui/ConfirmPanel";
import { ListGroup, ListPickRow, ListRow } from "@/components/ui/ListGroup";
import { useEventChange } from "@/hooks/useEventChange";
import { useLang, useT } from "@/i18n/lang";
import { formatLongDate, formatTime } from "@/lib/format";
import { ANSWER_DAY_VALUES } from "@/lib/scheduler";
import type { VoteEvent } from "@/lib/vote";

/**
 * A vote's deadline (#179). There is none unless the suggester gives it one:
 * when planning on a computer (a select), or on the vote's screen (on a
 * phone the only place, #258: Planlæg has no Flere detaljer), where the suggester can also settle it now
 * with the answers so far ("Afgør nu", asked first). Everyone else reads
 * when it is settled.
 */

/**
 * Ingen frist, or 1 to 7 days, as rows with a tick, grown out of the row
 * that opened it (`anchorId`, #175): `value` is the days chosen, null for
 * none, and undefined for a deadline already set (no row ticked: it is a
 * moment, not a number of days).
 */
function DeadlinePicker({
  open,
  onClose,
  anchorId,
  value,
  onPick,
}: {
  open: boolean;
  onClose: () => void;
  anchorId: string;
  value: number | null | undefined;
  onPick: (days: number | null) => void;
}) {
  const t = useT();
  const words = t.voteDeadline;
  const pick = (days: number | null) => {
    onPick(days);
    onClose();
  };
  return (
    <AnchoredPanel open={open} onClose={onClose} anchorId={anchorId} label={words.label}>
      <ListGroup className="mt-0">
        <ListPickRow
          type="radio"
          name="vote-deadline"
          checked={value === null}
          onChange={() => pick(null)}
          label={words.none}
        />
        {ANSWER_DAY_VALUES.map((days) => (
          <ListPickRow
            key={days}
            type="radio"
            name="vote-deadline"
            checked={value === days}
            onChange={() => pick(days)}
            label={t.common.days(days)}
          />
        ))}
      </ListGroup>
    </AnchoredPanel>
  );
}

/** The deadline's changes and settling now, with what goes wrong. */
function useDeadlineChanges(event: VoteEvent) {
  const deadline = useEventChange((days: number | null) => setVoteDeadline(event.id, days));
  const settle = useEventChange(() => settleVote(event.id));
  return { deadline, settle, error: (deadline.error ?? settle.error)?.message ?? null };
}

/**
 * The suggester's rows on a phone's vote screen: the deadline (none, or
 * when), opening the sheet, and "Afgør nu", asked first.
 */
export function PhoneVoteDeadline({ event }: { event: VoteEvent }) {
  const t = useT();
  const { lang } = useLang();
  const words = t.voteDeadline;
  const [picking, setPicking] = useState(false);
  const [asking, setAsking] = useState(false);
  const row = `${useId()}-deadline`;
  const { deadline, settle, error } = useDeadlineChanges(event);
  const value = event.answerBy
    ? words.at(formatLongDate(event.answerBy, lang), formatTime(event.answerBy))
    : words.none;
  return (
    <>
      <ListGroup>
        <ListRow
          id={row}
          icon={Hourglass}
          label={words.label}
          value={deadline.isPending ? <Loader2 className="h-4 w-4 animate-spin" /> : value}
          chevron
          onClick={() => setPicking(true)}
        />
        {!asking && (
          <ListRow
            label={<span className="text-primary">{words.settleNow}</span>}
            onClick={() => setAsking(true)}
          />
        )}
      </ListGroup>
      {asking && (
        <ConfirmPanel
          tone="neutral"
          message={words.settleAsk}
          confirmLabel={words.settleNow}
          busy={settle.isPending}
          onConfirm={() => settle.mutate(undefined, { onSuccess: () => setAsking(false) })}
          onCancel={() => setAsking(false)}
        />
      )}
      {error && <p className="mt-2 px-1 text-[0.8125rem] text-red-600">{error}</p>}
      <DeadlinePicker
        open={picking}
        onClose={() => setPicking(false)}
        anchorId={row}
        value={event.answerBy ? undefined : null}
        onPick={(days) => deadline.mutate(days)}
      />
    </>
  );
}
