import { UserRound } from "lucide-react";

import type { BlindDate } from "@/api/blindDates";
import { BlindHeading, BlindLeaf, BlindNote } from "@/components/blind/parts";
import EventScreen from "@/components/myEvents/phone/EventScreen";
import FlowButton from "@/components/ui/FlowButton";
import Notice from "@/components/ui/Notice";
import { useBlindAnswer } from "@/hooks/useBlindDates";
import { useLang, useT } from "@/i18n/lang";
import { blindDayFrom, blindHour, countWord } from "@/lib/blindDates";
import { capitalize } from "@/lib/format";

/** As many as fit beside each other on the smallest phone. */
const FACES = 6;

/**
 * "Er du med fredag?" (#311), pushed in Mine aftaler: a blind date that is on
 * without you, with how many are, and who they are once you are too. A yes
 * makes it an event of yours (`onJoined`, with its id).
 */
export default function BlindJoinScreen({
  blind,
  onJoined,
  onNo,
}: {
  blind: BlindDate;
  onJoined: (eventId: string) => void;
  onNo: () => void;
}) {
  const t = useT();
  const { lang } = useLang();
  const going = blind.going ?? 0;
  const join = useBlindAnswer("join", blind.id);
  const send = (yes: boolean) =>
    join.mutate(yes, { onSuccess: (event) => (event ? onJoined(event.id) : onNo()) });
  return (
    <EventScreen
      action={
        <div className="flex flex-col gap-2.5">
          <FlowButton
            onClick={() => send(true)}
            busy={join.isPending && join.variables}
            disabled={join.isPending}
          >
            {t.blind.joinYes}
          </FlowButton>
          <FlowButton
            quiet
            onClick={() => send(false)}
            busy={join.isPending && !join.variables}
            disabled={join.isPending}
          >
            {t.blind.no}
          </FlowButton>
          <div className="-mt-1.5">
            <BlindNote>{t.blind.joinSeen}</BlindNote>
          </div>
        </div>
      }
    >
      <div className="flex flex-col items-center pt-2 text-center">
        <BlindLeaf start={blind.start} />
        <div className="mt-5">
          <BlindHeading>
            {t.blind.happening(capitalize(blindDayFrom(blind.start, lang)))}
          </BlindHeading>
        </div>
        <p className="mt-1.5 text-[0.9375rem] text-muted-foreground">
          {t.blind.joinBody(blindHour(blind), capitalize(countWord(going, lang)))}
        </p>
        <div aria-hidden className="mt-4 flex gap-2.5">
          {Array.from({ length: Math.min(going, FACES) }, (_, i) => (
            <span
              key={i}
              className="flex h-11 w-11 items-center justify-center rounded-full bg-secondary text-muted-foreground"
            >
              <UserRound className="h-[22px] w-[22px]" />
            </span>
          ))}
        </div>
        {join.error && (
          <Notice tone="error" className="mt-3.5 w-full text-left">
            {join.error.message}
          </Notice>
        )}
      </div>
    </EventScreen>
  );
}
