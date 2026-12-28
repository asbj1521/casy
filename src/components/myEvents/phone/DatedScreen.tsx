import { useState } from "react";
import { CalendarX, LogOut } from "lucide-react";

import { answerDate } from "@/api/events";
import AddToCalendar from "@/components/AddToCalendar";
import BlindDetails from "@/components/blind/BlindDetails";
import EventImpactDetails from "@/components/myEvents/EventImpactDetails";
import { EdgeWarnings, ExitConfirm } from "@/components/myEvents/parts";
import DateTile from "@/components/myEvents/phone/DateTile";
import DaySlice from "@/components/myEvents/phone/DaySlice";
import EventScreen from "@/components/myEvents/phone/EventScreen";
import PeopleRow from "@/components/myEvents/phone/PeopleRow";
import PlaceNote from "@/components/myEvents/PlaceNote";
import ReportEventButton from "@/components/safety/ReportEventButton";
import YourTime from "@/components/time/YourTime";
import ConfirmPanel from "@/components/ui/ConfirmPanel";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useEventChange } from "@/hooks/useEventChange";
import { shownTitle } from "@/i18n/eventTitle";
import { useLang, useT } from "@/i18n/lang";
import { formatEventDate, formatTime } from "@/lib/format";
import type { DatedEvent } from "@/lib/myEvents";
import { runsEvent } from "@/lib/vote";

/**
 * An agreed event's screen in a phone's Aftaler (#177), shown more than
 * told: its date as a tile with the time beside it, your own day around it
 * (DaySlice, opening the day view), everyone's face with a tick for their
 * yes (PeopleRow, the suggester starred), its place and note, and what you
 * can do last, as rows: say you can't after all (an agreed vote, asked
 * first, moving it for everyone, #74), report it, cancel or leave. Its one
 * main action, pinned along the bottom, puts it in your calendar.
 * A blind date (#311) nobody suggested: anyone on it writes what and where
 * (BlindDetails), and there is nobody to report for it.
 */
export default function DatedScreen({
  event,
  onOpenDay,
}: {
  event: DatedEvent;
  onOpenDay: (day: number) => void;
}) {
  const t = useT();
  const { lang } = useLang();
  const [exiting, setExiting] = useState<"exit" | "callOff" | null>(null);
  const [backingOut, setBackingOut] = useState(false);
  const backOut = useEventChange(() => answerDate(event.id, event.currentDate.id, "declined"));
  const blind = event.blind !== undefined;
  const title = shownTitle(event, t, lang);
  const start = Date.parse(event.currentDate.start);
  const end = Date.parse(event.currentDate.end);
  const when =
    event.settings.kind === "single"
      ? `${formatTime(event.currentDate.start)}-${formatTime(event.currentDate.end)}`
      : formatEventDate(event.settings.kind, event.currentDate, lang);

  return (
    <EventScreen action={<AddToCalendar event={event} flow />}>
      <div className="mt-2 flex items-center gap-4">
        <DateTile start={start} size="hero" />
        <div className="min-w-0">
          {/* The group is the sheet's title; here what it is, and when. */}
          <p className="truncate text-[1.0625rem] font-semibold text-foreground">{title}</p>
          <p className="text-[0.9375rem] tabular-nums text-muted-foreground">{when}</p>
          {/* The time in the viewer's own clock, where it isn't Danish time. */}
          <YourTime
            kind={event.settings.kind}
            date={event.currentDate}
            className="text-[0.8125rem]"
          />
        </div>
      </div>

      <div className="mt-5">
        <DaySlice start={start} end={end} label={title} onOpen={onOpenDay} />
      </div>

      <div className="mt-5">
        <PeopleRow
          invitees={event.invitees}
          suggesterId={event.createdBy.id}
          standing={(p) => p.response ?? "waiting"}
          optional={event.settings.people?.optional}
        />
        {/* Always so, whoever has said what: it gives nobody away. */}
        {blind && (
          <p className="mt-2.5 text-[0.8125rem] text-muted-foreground">{t.blind.askedAll}</p>
        )}
      </div>

      <EdgeWarnings event={event} className="mt-4" />
      {blind ? (
        <BlindDetails event={event} />
      ) : (
        <PlaceNote event={event} readOnly className="mt-4" />
      )}
      <EventImpactDetails event={event} className="mt-4" />

      {backOut.error && (
        <Notice tone="error" bare className="mt-4">
          {backOut.error.message}
        </Notice>
      )}
      {exiting ? (
        <ExitConfirm
          event={event}
          callOff={exiting === "callOff"}
          onCancel={() => setExiting(null)}
        />
      ) : backingOut ? (
        <ConfirmPanel
          message={t.swipe.moveConfirm}
          confirmLabel={t.swipe.moveYes}
          cancelLabel={t.swipe.moveKeep}
          busy={backOut.isPending}
          onConfirm={() => backOut.mutate(undefined, { onSettled: () => setBackingOut(false) })}
          onCancel={() => setBackingOut(false)}
        />
      ) : (
        <ListGroup>
          {event.mode === "vote" && (
            <ListRow
              icon={CalendarX}
              label={t.events.cantAfterAll}
              tone="primary"
              onClick={() => setBackingOut(true)}
            />
          )}
          {!blind && <ReportEventButton event={event} as="row" />}
          <ListRow
            icon={LogOut}
            label={
              blind
                ? t.blind.cant
                : event.createdBy.isYou
                  ? t.events.cancelEvent
                  : t.events.leaveEvent
            }
            tone="danger"
            onClick={() => setExiting("exit")}
          />
          {/* Whoever suggested it is gone (#339): anyone left may call it off. */}
          {runsEvent(event) && !event.createdBy.isYou && (
            <ListRow
              icon={CalendarX}
              label={t.events.cancelEvent}
              tone="danger"
              onClick={() => setExiting("callOff")}
            />
          )}
        </ListGroup>
      )}
    </EventScreen>
  );
}
