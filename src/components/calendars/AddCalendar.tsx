import { Fragment, useState } from "react";
import { Link } from "react-router-dom";
import { Ellipsis, Loader2 } from "lucide-react";

import type { CalendarConnectionStatus } from "@/api/calendars";
import { addTargetId, APP_MORE, PROVIDER_BRANDS } from "@/components/calendarProviders";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import type { Messages } from "@/i18n/da";
import { useT } from "@/i18n/lang";
import { isNativeApp } from "@/lib/nativeApp";
import { cn } from "@/lib/utils";
import type { CalendarProvider } from "@/types";

/** Where one provider stands, for its tile or row. */
interface ProviderState {
  id: CalendarProvider;
  /** How many of its accounts are connected. */
  connected: number;
  /** Its newest attempt is still connecting (back from Google or Outlook). */
  pending: boolean;
  /** Why its newest attempt failed, if it did. */
  failed: string | null;
  /** Its form is open, or it was picked before arriving (?connect=). */
  chosen: boolean;
}

function providerStates(
  offer: CalendarProvider[],
  connections: CalendarConnectionStatus[],
  busy: CalendarProvider | null,
  chosen: CalendarProvider | null,
  t: Messages,
): ProviderState[] {
  return offer.map((id) => {
    // Newest first, as calendar-status orders them: the first is the latest attempt.
    const attempts = connections.filter((c) => c.provider === id);
    const latest = attempts[0];
    return {
      id,
      connected: attempts.filter((c) => c.status === "connected").length,
      pending: latest?.status === "pending" || busy === id,
      failed:
        latest?.status === "error" ? (latest.error_message ?? t.providerCard.unknownError) : null,
      chosen: chosen === id,
    };
  });
}

/**
 * "Add a calendar": the providers on offer (the four, and the phone itself
 * in the iPhone app) with what each one covers, as tiles on a computer and as
 * list rows on a phone. Choosing Google or Outlook leaves for its consent
 * screen; Apple and the link open their form under this section (the page
 * draws it); the phone asks iOS and sends its calendars.
 *
 * In the iPhone app (#141) the phone's own calendars come first, and the other
 * ways (APP_MORE) fold away under one row, the same before and after connecting
 * (#229), open when one of them is picked, connecting or failed.
 */
export default function AddCalendar({
  offer,
  connections,
  statusPending,
  busy,
  chosen,
  onConnect,
}: {
  /** The providers to offer, in order (ADD_HERE, less this phone once connected). */
  offer: CalendarProvider[];
  connections: CalendarConnectionStatus[];
  /** calendar-status hasn't answered yet, so nobody knows what is linked. */
  statusPending: boolean;
  /** Connecting right now, without leaving the page (the phone). */
  busy: CalendarProvider | null;
  chosen: CalendarProvider | null;
  onConnect: (provider: CalendarProvider) => void;
}) {
  const t = useT();
  const states = providerStates(offer, connections, busy, chosen, t);
  const failures = states.filter((s) => s.failed);
  const [moreOpen, setMoreOpen] = useState(false);

  const folded = isNativeApp ? APP_MORE : [];
  const main = states.filter((s) => !folded.includes(s.id));
  const more = states.filter((s) => folded.includes(s.id));
  const showMore = moreOpen || more.some((s) => s.chosen || s.pending || s.failed);
  const shown = showMore ? [...main, ...more] : main;
  const guides = shown.map((s) => s.id).filter((id) => PROVIDER_BRANDS[id].helpTo);
  return (
    <>
      <ListGroup
        // With only the other ways left, their own row says it all.
        title={main.length > 0 ? t.calendarAccounts.add : undefined}
        footnote={
          guides.length > 0 && (
            <>
              {t.calendarAccounts.help}{" "}
              {guides.map((id, i) => (
                <Fragment key={id}>
                  {i > 0 && ", "}
                  <Link
                    to={PROVIDER_BRANDS[id].helpTo ?? "/"}
                    className="underline underline-offset-2"
                  >
                    {t.calendarView.providerNames[id]}
                  </Link>
                </Fragment>
              ))}
            </>
          )
        }
      >
        {main.map(row)}
        {more.length > 0 && (
          <ListRow
            icon={Ellipsis}
            label={t.calendarAccounts.more}
            detail={t.calendarAccounts.moreDetail}
            expanded={showMore}
            onClick={() => setMoreOpen(!showMore)}
          />
        )}
        {showMore && more.map(row)}
      </ListGroup>
      <Failures failures={failures} />
    </>
  );

  function row(state: ProviderState) {
    const brand = PROVIDER_BRANDS[state.id];
    const waiting = statusPending || state.pending;
    return (
      <ListRow
        key={state.id}
        id={addTargetId(state.id)}
        leading={
          <span
            className={cn(
              "flex h-9 w-9 shrink-0 items-center justify-center rounded-full",
              brand.badgeClass,
            )}
          >
            {brand.icon}
          </span>
        }
        label={t.providers[state.id].label}
        // In the app, the phone's Apple calendar is in by importing the phone.
        detail={
          isNativeApp && state.id === "apple"
            ? t.calendarAccounts.appleElsewhere
            : t.connectPrompt.hints[state.id]
        }
        value={waiting ? <Loader2 className="h-4 w-4 animate-spin" /> : null}
        selected={state.chosen}
        onClick={waiting ? undefined : () => onConnect(state.id)}
        chevron
      />
    );
  }
}

/** A phone's failed attempts, under the list, with the real reason. */
function Failures({ failures }: { failures: ProviderState[] }) {
  const t = useT();
  return failures.map((state) => (
    <Notice key={state.id} tone="error" className="mt-3">
      {t.providers[state.id].label}: {t.providerCard.lastFailed(state.failed ?? "")}
    </Notice>
  ));
}
