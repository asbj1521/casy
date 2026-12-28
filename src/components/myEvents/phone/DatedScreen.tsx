import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { CalendarCheck, CalendarClock, CalendarX, LogOut } from "lucide-react";

import { answerDate, keepComing, type EventAsk } from "@/api/events";
import { groupsQuery } from "@/api/groups";
import AddToCalendar from "@/components/AddToCalendar";
import EventDetails from "@/components/myEvents/EventDetails";
import EventImpactDetails from "@/components/myEvents/EventImpactDetails";
import { EdgeWarnings, ExitConfirm } from "@/components/myEvents/parts";
import AskMore from "@/components/myEvents/phone/AskMore";
import DateTile from "@/components/myEvents/phone/DateTile";
import DaySlice from "@/components/myEvents/phone/DaySlice";
import EventScreen from "@/components/myEvents/phone/EventScreen";
import PeopleRow from "@/components/myEvents/phone/PeopleRow";
import ReportEventButton from "@/components/safety/ReportEventButton";
import YourTime from "@/components/time/YourTime";
import ConfirmPanel from "@/components/ui/ConfirmPanel";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useSignedInUser } from "@/context/auth";
import { useAskAnswer } from "@/hooks/useEventAsks";
import { useEventChange } from "@/hooks/useEventChange";
import { shownTitle } from "@/i18n/eventTitle";
import { useLang, useT } from "@/i18n/lang";
import { askedPeople, canBeAsked } from "@/lib/eventAsks";
import { formatEventDate, formatTime } from "@/lib/format";
import type { DatedEvent } from "@/lib/myEvents";
import { isOptional, runsEvent } from "@/lib/vote";

/**
 * An agreed event's screen in a phone's Aftaler (#177), shown more than
 * told: its date as a tile with the time beside it, your own day around it
 * (DaySlice, opening the day view), everyone's face with a tick for their
 * yes (PeopleRow, the suggester starred), its place and note, and what you
 * can do last, as rows: say you can't after all (an agreed vote, asked
 * first, moving it for everyone, #74), report it, cancel or leave. Its one
 * main action, pinned along the bottom, puts it in your calendar.
 * A blind date (#311) nobody suggested: anyone on it writes what and where
 * (EventDetails), and there is nobody to report for it.
 * Those in the group who aren't on it can be asked (AskMore, #342). For one of
 * them (`ask`) this is the same screen, with "Er du med?" for its action and
 * nothing else to do. Something new in your own calendar at the same time
 * (`clash`, #343) is said right under your day, with the two ways on.
 */
export default function DatedScreen({
  event,
  ask,
  onAnswered,
  onOpenDay,
}: {
  event: DatedEvent;
  ask?: EventAsk;
  onAnswered?: (yes: boolean) => void;
  onOpenDay: (day: number) => void;
}) {
  const t = useT();
  const { lang } = useLang();
  const [exiting, setExiting] = useState<"exit" | "callOff" | null>(null);
  const [backingOut, setBackingOut] = useState(false);
  const backOut = useEventChange(() => answerDate(event.id, event.currentDate.id, "declined"));
  const blind = event.blind !== undefined;
  const keep = useEventChange(() => keepComing(event.id));
  const { data: groups } = useQuery(groupsQuery(useSignedInUser().id));
  const members = groups?.find((g) => g.id === event.group.id)?.members ?? [];
  // Your no moves the date (an agreed vote). A blind date is left instead, and so is an event
  // your answer decides nothing on, as when you were asked to it later (#342).
  const you = event.invitees.find((i) => i.isYou)?.profileId;
  const movable = event.mode === "vote" && !blind && !(you && isOptional(event, you));
  const title = shownTitle(event, t, lang);
  const start = Date.parse(event.currentDate.start);
  const end = Date.parse(event.currentDate.end);
  const when =
    event.settings.kind === "single"
      ? `${formatTime(event.currentDate.start)}-${formatTime(event.currentDate.end)}`
      : formatEventDate(event.settings.kind, event.currentDate, lang);

  return (
    <EventScreen
      action={
        ask ? <AskAnswer ask={ask} onAnswered={onAnswered} /> : <AddToCalendar event={event} />
      }
    >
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

      {ask && (
        <p className="mt-4 text-[0.9375rem] font-medium text-foreground">
          {t.joining.asks(ask.askedBy)}
        </p>
      )}

      <div className="mt-5">
        <DaySlice start={start} end={end} label={title} onOpen={onOpenDay} />
      </div>

      {event.clash && (
        <ListGroup className="mt-5">
          <ListRow
            icon={CalendarClock}
            label={<span className="whitespace-normal">{t.joining.clash}</span>}
          />
          <ListRow
            icon={CalendarCheck}
            label={t.joining.keep}
            tone="primary"
            onClick={() => keep.mutate()}
          />
          <ListRow
            icon={CalendarX}
            label={t.events.cantAfterAll}
            tone="primary"
            onClick={() => (movable ? setBackingOut(true) : setExiting("exit"))}
          />
        </ListGroup>
      )}
      {keep.error && (
        <Notice tone="error" bare className="mt-4">
          {keep.error.message}
        </Notice>
      )}

      <div className="mt-5">
        <PeopleRow
          invitees={event.invitees}
          suggesterId={event.createdBy.id}
          standing={(p) => p.response ?? "waiting"}
          optional={ask ? [] : event.settings.people?.optional}
          asked={askedPeople(event, members)}
        />
        {/* Always so, whoever has said what: it gives nobody away. */}
        {blind && (
          <p className="mt-2.5 text-[0.8125rem] text-muted-foreground">{t.blind.askedAll}</p>
        )}
      </div>

      <EdgeWarnings event={event} className="mt-4" />
      <EventDetails event={event} />
      <EventImpactDetails event={event} className="mt-4" />

      {backOut.error && (
        <Notice tone="error" bare className="mt-4">
          {backOut.error.message}
        </Notice>
      )}
      {ask ? null : exiting ? (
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
          {!blind && <AskMore event={event} missing={canBeAsked(event, members)} />}
          {movable && !event.clash && (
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

/** Your answer to "Er du med?" (#342): a yes makes it an event of yours. */
function AskAnswer({ ask, onAnswered }: { ask: EventAsk; onAnswered?: (yes: boolean) => void }) {
  const t = useT();
  const answer = useAskAnswer(ask.id);
  const button = (yes: boolean) => ({
    onClick: () => answer.mutate(yes, { onSuccess: () => onAnswered?.(yes) }),
    busy: answer.isPending && answer.variables === yes,
    disabled: answer.isPending,
  });
  return (
    <div className="flex flex-col gap-2.5">
      {answer.error && (
        <Notice tone="error" bare>
          {answer.error.message}
        </Notice>
      )}
      <FlowButton {...button(true)}>{t.blind.joinYes}</FlowButton>
      <FlowButton quiet {...button(false)}>
        {t.blind.no}
      </FlowButton>
    </div>
  );
}
