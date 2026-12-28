import { useState, type ReactNode } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { CalendarPlus, Check } from "lucide-react";

import { calendarStatusQuery, primaryCalendarQuery, updatePrimaryCalendar } from "@/api/calendars";
import {
  addToMyCalendar,
  eventCalendarFile,
  eventsQueryKey,
  type SuggestedEvent,
} from "@/api/events";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListPickRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useSignedInUser } from "@/context/auth";
import { syncPhone } from "@/hooks/usePhoneCalendarSync";
import { useT } from "@/i18n/lang";
import { isNativeApp } from "@/lib/nativeApp";
import { phoneConnectionId } from "@/lib/phoneCalendar";
import { primaryName, primaryOptions } from "@/lib/primaryCalendar";

/** Hand the browser a file to save (or, on a phone, to open in Calendar). */
function saveFile(filename: string, text: string, type: string) {
  const url = URL.createObjectURL(new Blob([text], { type }));
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  // Some browsers read the file after the click returns.
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

/**
 * "Add to my calendar" at the bottom of an agreed event's screen (#177): a
 * glass capsule, quiet with a tick once it is in, what happens as a footnote.
 *
 * With a primary calendar, Casy puts the event straight into it. Without one
 * but with a calendar Casy may write to, it asks which one each time (#338):
 * the choice is for this event alone, unless "always use this one" is ticked,
 * which makes it the primary calendar. With none at all, it downloads the
 * event as a calendar file instead, which any calendar app can open. If the
 * last sync found the entry deleted from the calendar by hand, it says so and
 * the button adds it again.
 */
export default function AddToCalendar({ event }: { event: SuggestedEvent }) {
  const t = useT();
  const words = t.addToCalendar;
  const user = useSignedInUser();
  const queryClient = useQueryClient();
  const { data: primary } = useQuery(primaryCalendarQuery(user.id));
  const { data: connections } = useQuery(calendarStatusQuery(user.id));
  const [choosing, setChoosing] = useState(false);
  const [chosen, setChosen] = useState("");
  const [always, setAlways] = useState(false);

  const options = primaryOptions(connections ?? [], null);
  const writableIds = options.flatMap((g) => g.calendars.map((c) => c.id));
  const nameOf = (id: string | null | undefined) => primaryName(connections ?? [], id ?? null);

  const add = useMutation({
    mutationFn: async (calendarId: string | null) => {
      if (calendarId && always) await updatePrimaryCalendar(queryClient, user.id, { calendarId });
      const data = await addToMyCalendar(event.id, calendarId);
      // A phone calendar is written by the app: in the app, right away (the
      // send writes it, and fetches My events again once it is in).
      const mine = data.events.find((e) => e.id === event.id)?.myCalendar;
      const onThisPhone =
        isNativeApp && mine?.state === "adding" && !!mine.onPhone && !!phoneConnectionId(user.id);
      if (onThisPhone) await syncPhone(queryClient, user.id, { create: false }).catch(() => null);
      return { ...data, onThisPhone };
    },
    onSuccess: (data) => {
      // Written on the phone: the answer above is from before, so the list
      // fetched since is kept rather than replaced by it.
      if (!data.onThisPhone) queryClient.setQueryData(eventsQueryKey(user.id), data.events);
      setChoosing(false);
    },
    // A failure still changed something (the event is now waiting to be
    // added), so the list is fetched again to show it.
    onError: () => void queryClient.invalidateQueries({ queryKey: eventsQueryKey(user.id) }),
  });
  const download = useMutation({
    mutationFn: () => eventCalendarFile(event.id),
    onSuccess: ({ filename, ics }) => saveFile(filename, ics, "text/calendar;charset=utf-8"),
  });

  const error = (add.error ?? download.error)?.message ?? null;
  const footnote = (text: ReactNode) => (
    <p className="mt-1.5 px-4 text-center text-xs text-muted-foreground">{text}</p>
  );
  const canChoose = !primary && writableIds.length > 0;
  const press = () => {
    add.reset();
    download.reset();
    if (primary) add.mutate(null);
    else if (canChoose) {
      setChosen(writableIds.length === 1 ? writableIds[0] : "");
      setAlways(false);
      setChoosing(true);
    } else download.mutate();
  };

  let body: ReactNode;
  if (event.myCalendar?.state === "added") {
    const where = nameOf(event.myCalendar.calendarId);
    body = (
      <FlowButton quiet disabled>
        <Check className="h-5 w-5 text-emerald-600" />
        {where ? words.added(where) : words.addedFallback}
      </FlowButton>
    );
  } else if (event.myCalendar?.state === "adding" && !add.isPending) {
    const onPhone = !!event.myCalendar.onPhone;
    // On the website: only the phone's app can put it in.
    const waits = onPhone && !isNativeApp;
    body = (
      <>
        <FlowButton quiet onClick={() => add.mutate(null)} disabled={waits}>
          {waits ? words.onPhone : words.tryAgain}
        </FlowButton>
        {!waits &&
          footnote(
            event.myCalendar.error ? (onPhone ? words.notYetPhone : words.notYet) : words.adding,
          )}
      </>
    );
  } else if (choosing) {
    body = (
      <>
        <p className="mb-3 px-4 text-[0.9375rem] font-medium text-foreground">
          {words.chooseTitle}
        </p>
        {options.map((group) => (
          <ListGroup key={group.account} title={group.account} className="mb-3 mt-0">
            {group.calendars.map((c) => (
              <ListPickRow
                key={c.id}
                type="radio"
                name="add-to-calendar"
                checked={chosen === c.id}
                onChange={() => setChosen(c.id)}
                label={c.name}
              />
            ))}
          </ListGroup>
        ))}
        <ListGroup footnote={words.alwaysHelp} className="mb-3 mt-0">
          <ListPickRow
            type="checkbox"
            checked={always}
            onChange={() => setAlways(!always)}
            label={words.always}
          />
        </ListGroup>
        <FlowButton onClick={() => add.mutate(chosen)} disabled={!chosen} busy={add.isPending}>
          {words.useAndAdd}
        </FlowButton>
        <div className="mt-2 flex items-center justify-between px-2 text-[0.9375rem]">
          <button
            type="button"
            onClick={() => setChoosing(false)}
            disabled={add.isPending}
            className="text-muted-foreground"
          >
            {t.common.cancel}
          </button>
          <button
            type="button"
            onClick={() => download.mutate()}
            disabled={download.isPending}
            className="font-medium text-primary"
          >
            {words.downloadInstead}
          </button>
        </div>
      </>
    );
  } else {
    const gone = event.myCalendar?.state === "gone";
    const busy = add.isPending || download.isPending;
    const into = nameOf(primary?.calendarId);
    body = (
      <>
        {gone && footnote(words.gone)}
        <FlowButton onClick={press} busy={busy}>
          {!busy && <CalendarPlus className="h-5 w-5" />}
          {gone ? words.addAgain : words.button}
        </FlowButton>
        {footnote(
          primary
            ? into
              ? words.goesInto(into)
              : words.goesIntoFallback
            : canChoose
              ? words.willAsk
              : words.asFile,
        )}
      </>
    );
  }

  return (
    <div className="min-w-0">
      {body}
      {error && (
        <Notice tone="error" bare className="mt-2">
          {error}
        </Notice>
      )}
    </div>
  );
}
