import { type RefObject } from "react";
import { useQuery } from "@tanstack/react-query";
import { CalendarCheck, CalendarSearch, User, type LucideIcon } from "lucide-react";

import { friendsQuery, invitationsQuery, shareAsks } from "@/api/groups";
import { useSignedInUser } from "@/context/auth";
import { useEventsBadge } from "@/hooks/useEventsBadge";
import { useT } from "@/i18n/lang";
import { ZOOM } from "@/components/swipe/morph";
import { cn } from "@/lib/utils";

/**
 * The home page's buttons (#169), floating in glass along the bottom of the
 * months: Aftaler on the left, Planlæg in the middle, the profile on the
 * right. They take the place of the tab bar. Each opens its sheet over the
 * calendar, grown out of the button pressed (the refs). Hidden while a day,
 * a sheet or the plan is open, but never unmounted: Planlæg's sent dates fly
 * into the Aftaler button (data-tab-icon), measured where it stands. Under
 * every sheet (z-20, as the Planlæg button was), and over the pile only while
 * the dates fly (`flight`).
 *
 * A sheet grows out of its button and shrinks back into it, so the bar goes
 * and comes back at once with it, never fading (#207): as a sheet starts to
 * close, its button is already there. Only a day fades it (`fade`), and back
 * from a day it fades in as the day zooms into the month (`zoomingOut`).
 *
 * CSS glass everywhere, the app included (#207). Apple's native Liquid Glass
 * (#191) is drawn above the whole web view, so it had to be swapped for the
 * CSS glass under every sheet and back, and each swap showed (a blink, a
 * flash or a fade). It returns with the native app (#192), sheets and all.
 */
export default function HomeBar({
  hidden,
  flight,
  fade = false,
  zoomingOut = false,
  onEvents,
  onPlan,
  onProfile,
  prefetch,
  eventsRef,
  planRef,
  profileRef,
}: {
  hidden: boolean;
  flight: boolean;
  /** A day is opening or closing over the month: the bar fades with it. Otherwise it goes and comes at once. */
  fade?: boolean;
  /** A day is zooming back into the month: the fade-in takes as long as the zoom. */
  zoomingOut?: boolean;
  onEvents: () => void;
  onPlan: () => void;
  onProfile: () => void;
  /** A finger touches a button: its sheet's code is fetched now, ahead of the press. */
  prefetch?: { events?: () => void; plan?: () => void; profile?: () => void };
  eventsRef?: RefObject<HTMLButtonElement | null>;
  planRef?: RefObject<HTMLButtonElement | null>;
  profileRef?: RefObject<HTMLButtonElement | null>;
}) {
  const t = useT();
  const userId = useSignedInUser().id;
  // Each badge sits on the button that leads to the answer: votes waiting on
  // you on Aftaler, group invitations and friends who ask to share calendars on
  // the profile (its rows say which).
  const eventsBadge = useEventsBadge();
  const { data: invitations } = useQuery(invitationsQuery(userId));
  const { data: friends } = useQuery(friendsQuery(userId));

  return (
    <div
      aria-hidden={hidden}
      inert={hidden}
      className={cn(
        "fixed inset-x-4 bottom-[max(env(safe-area-inset-bottom),0.75rem)] flex items-center gap-3",
        fade && "transition-opacity duration-200",
        flight ? "z-[65]" : "z-20",
        hidden && "pointer-events-none opacity-0",
      )}
      style={fade && zoomingOut ? { transitionDuration: `${ZOOM.outMs}ms` } : undefined}
    >
      <RoundButton
        ref={eventsRef}
        icon={CalendarCheck}
        label={t.nav.eventsShort}
        badge={eventsBadge}
        onClick={onEvents}
        onPointerDown={prefetch?.events}
        // Where Planlæg's sent dates fly to (#102).
        target="/events"
      />
      <button
        ref={planRef}
        type="button"
        onClick={onPlan}
        onPointerDown={prefetch?.plan}
        className="glass-pill flex h-12 min-w-0 flex-1 items-center justify-center gap-2 rounded-full px-4 text-[1.0625rem] font-semibold text-primary transition active:scale-95"
      >
        <CalendarSearch className="h-5 w-5 shrink-0" />
        <span className="truncate">{t.planFromCalendar.button}</span>
      </button>
      <RoundButton
        ref={profileRef}
        icon={User}
        label={t.nav.profileShort}
        badge={(invitations?.length ?? 0) + shareAsks(friends)}
        onClick={onProfile}
        onPointerDown={prefetch?.profile}
      />
    </div>
  );
}

function RoundButton({
  ref,
  icon: Icon,
  label,
  badge,
  onClick,
  onPointerDown,
  target,
}: {
  ref?: RefObject<HTMLButtonElement | null>;
  icon: LucideIcon;
  label: string;
  badge?: number;
  onClick: () => void;
  onPointerDown?: () => void;
  target?: string;
}) {
  const t = useT();
  return (
    <button
      ref={ref}
      type="button"
      onClick={onClick}
      onPointerDown={onPointerDown}
      aria-label={label}
      title={label}
      data-tab-icon={target}
      className="glass-pill relative flex h-12 w-12 shrink-0 items-center justify-center rounded-full text-primary transition active:scale-95"
    >
      <Icon className="h-6 w-6" strokeWidth={2} />
      {!!badge && (
        <span
          aria-label={t.nav.waitingForAnswer(badge)}
          className="absolute -right-1 -top-1 flex h-5 min-w-5 items-center justify-center rounded-full bg-cta px-1 text-[11px] font-semibold leading-none text-white"
        >
          {badge}
        </span>
      )}
    </button>
  );
}
