import type { BlindDate } from "@/api/blindDates";
import type { EventAsk, SuggestedEvent } from "@/api/events";
import NoEvents from "@/components/myEvents/NoEvents";
import EventRows from "@/components/myEvents/phone/EventRows";
import { phoneEventGroups } from "@/lib/myEvents";

/**
 * A phone's Aftaler (#103, #177): the three groups of rows, or the way to
 * plan something when there is nothing yet.
 */
export default function EventRowsPage({
  events,
  joinable,
  asks,
  onAnswer,
  onOpen,
  onJoin,
}: {
  events: SuggestedEvent[];
  /** Blind dates on without you (#311). */
  joinable: BlindDate[];
  /** Events you are asked to (#342). */
  asks: EventAsk[];
  onAnswer: (id: string) => void;
  onOpen: (id: string) => void;
  onJoin: (id: string) => void;
}) {
  const groups = phoneEventGroups(events);
  const rows = [joinable, asks, groups.answer, groups.coming, groups.past];
  if (rows.every((r) => r.length === 0)) return <NoEvents />;
  return (
    <EventRows
      {...groups}
      joinable={joinable}
      asks={asks}
      onAnswer={onAnswer}
      onOpen={onOpen}
      onJoin={onJoin}
    />
  );
}
