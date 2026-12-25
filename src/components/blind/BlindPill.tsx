import type { Ref } from "react";

import type { BlindDate } from "@/api/blindDates";
import BlindRing from "@/components/blind/BlindRing";
import HomePill from "@/components/calendarView/HomePill";
import { useLang, useT } from "@/i18n/lang";
import { blindDayFrom } from "@/lib/blindDates";
import { APP_TIME_ZONE, localDate } from "@/lib/zone";

/**
 * "Skal I ses fredag?" (#311): a blind date you haven't answered, on the home
 * page over the vote pill, its day knocking in time with the month's.
 */
export default function BlindPill({
  blind,
  knocking,
  hidden,
  zoomingOut,
  raised,
  onOpen,
  buttonRef,
}: {
  blind: BlindDate;
  knocking: boolean;
  hidden: boolean;
  zoomingOut?: boolean;
  /** A vote's pill has the spot over the buttons. */
  raised: boolean;
  onOpen: () => void;
  buttonRef?: Ref<HTMLButtonElement>;
}) {
  const t = useT();
  const { lang } = useLang();
  const at = Date.parse(blind.start);
  return (
    <HomePill
      leading={
        <BlindRing
          mark={{ lines: blind.people?.length ?? 2, closed: false, knocks: true }}
          size={27}
          knocking={knocking}
        >
          <span aria-hidden className="text-foreground">
            {localDate(at, APP_TIME_ZONE).day}
          </span>
        </BlindRing>
      }
      hidden={hidden}
      zoomingOut={zoomingOut}
      raised={raised}
      onClick={onOpen}
      buttonRef={buttonRef}
    >
      {t.blind.pill(blindDayFrom(blind.start, lang))}
    </HomePill>
  );
}
