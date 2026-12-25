import { useState } from "react";
import { useReducedMotion } from "framer-motion";
import { EyeOff } from "lucide-react";

import type { BlindDate } from "@/api/blindDates";
import { BlindHeading, BlindLeaf, BlindNote, LEAF } from "@/components/blind/parts";
import Avatar from "@/components/ui/Avatar";
import FlowButton from "@/components/ui/FlowButton";
import LogoMark from "@/components/ui/LogoMark";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { useBlindAnswer } from "@/hooks/useBlindDates";
import { useLang, useT } from "@/i18n/lang";
import { LOCALE } from "@/i18n/locale";
import { blindDayFrom, blindHour, countWord } from "@/lib/blindDates";
import { capitalize } from "@/lib/format";
import { cn } from "@/lib/utils";

/** As many faces as fit beside each other on the smallest phone. */
const FACES = 6;

/**
 * Blind date's one question (#311), opened from its day or the pill: the day
 * as a leaf, whether it should become something, and that nobody sees who
 * answered, or what. Answered, the leaf turns to the group's picture and says
 * the same whatever the answer was; until it is settled, Ret svar turns it
 * back. The page gives it a new `key` each time it opens.
 */
export default function BlindSheet({
  open,
  blind,
  onClose,
}: {
  open: boolean;
  /** As it was when the sheet opened: kept should it be settled meanwhile. */
  blind: BlindDate;
  onClose: () => void;
}) {
  const t = useT();
  const { lang } = useLang();
  const reduce = useReducedMotion();
  const [turned, setTurned] = useState(blind.answered === true);
  const answer = useBlindAnswer("answer", blind.id);
  const send = (yes: boolean) => answer.mutate(yes, { onSuccess: () => setTurned(true) });
  const people = blind.people ?? [];
  const count = countWord(people.length, lang);
  const side = "absolute inset-0 [backface-visibility:hidden] [-webkit-backface-visibility:hidden]";

  return (
    <Sheet
      open={open}
      onClose={onClose}
      title={t.blind.title}
      closeLabel={turned ? t.common.done : t.invite.close}
    >
      <div className="flex flex-col items-center pt-2 text-center">
        <div className="[perspective:900px]">
          <div
            className={cn(
              LEAF,
              "relative [transform-style:preserve-3d]",
              !reduce &&
                "transition-transform duration-[600ms] ease-[cubic-bezier(0.45,0.05,0.3,1)]",
            )}
            style={{ transform: `rotateY(${turned ? 180 : 0}deg)` }}
          >
            <div className={side} aria-hidden={turned}>
              <BlindLeaf start={blind.start} />
            </div>
            <div aria-hidden className={side} style={{ transform: "rotateY(180deg)" }}>
              <GroupLeaf picture={blind.group.pictureUrl} />
            </div>
          </div>
        </div>

        {turned ? (
          <div className="animate-blind-kept flex w-full flex-col items-center">
            <div className="mt-5" role="status">
              <BlindHeading>{t.blind.kept}</BlindHeading>
              <p className="mt-1.5 text-[0.9375rem] text-muted-foreground">
                {t.blind.keptBody(blind.group.name, blindDayFrom(blind.start, lang))}
              </p>
            </div>
            <div className="mt-5 w-full">
              <FlowButton quiet onClick={() => setTurned(false)}>
                {t.blind.change}
              </FlowButton>
            </div>
            <BlindNote>{t.blind.same}</BlindNote>
          </div>
        ) : (
          <>
            <p className="mt-5 text-[0.9375rem] font-semibold text-primary">{t.blind.found}</p>
            <div className="mt-1">
              <BlindHeading>{t.blind.heading}</BlindHeading>
            </div>
            <p className="mt-1.5 text-[0.9375rem] text-muted-foreground">
              {t.blind.when(blind.group.name, blindHour(blind))}{" "}
              {blind.everyone ? t.blind.allCan(count) : t.blind.someCan(capitalize(count))}
            </p>
            <Faces
              people={people}
              label={new Intl.ListFormat(LOCALE[lang], { type: "conjunction" }).format(
                people.map((p) => (p.isYou ? t.events.you : p.name)),
              )}
            />
            <p className="mt-2.5 text-[0.875rem] text-muted-foreground">{t.blind.secret}</p>
            <div className="mt-5 flex w-full flex-col gap-2.5">
              <Answer
                words={t.blind.yes}
                seen={t.blind.yesSeen}
                busy={answer.isPending && answer.variables}
                disabled={answer.isPending}
                onClick={() => send(true)}
              />
              <Answer
                quiet
                words={t.blind.no}
                seen={t.blind.noSeen}
                busy={answer.isPending && !answer.variables}
                disabled={answer.isPending}
                onClick={() => send(false)}
              />
            </div>
          </>
        )}
        {answer.error && !turned && (
          <Notice tone="error" className="mt-3.5 w-full text-left">
            {answer.error.message}
          </Notice>
        )}
      </div>
    </Sheet>
  );
}

/** What you say, and right under it who will ever see it. */
function Answer({
  words,
  seen,
  ...button
}: {
  words: string;
  seen: string;
  quiet?: boolean;
  busy: boolean;
  disabled: boolean;
  onClick: () => void;
}) {
  return (
    <FlowButton tall {...button}>
      <span className="flex flex-col items-center gap-0.5">
        {words}
        <span className="flex items-center gap-1 text-[0.8125rem] font-normal text-muted-foreground">
          <EyeOff aria-hidden className="h-3.5 w-3.5" />
          {seen}
        </span>
      </span>
    </FlowButton>
  );
}

/** The leaf's other side: the group's picture, or the app's own logo when it has none. */
function GroupLeaf({ picture }: { picture: string | null }) {
  const [broken, setBroken] = useState(false);
  return (
    <div
      className={cn(
        LEAF,
        "flex items-center justify-center overflow-hidden bg-[#FF4D00] shadow-[0_8px_24px_rgba(0,0,0,0.18)]",
      )}
    >
      {picture && !broken ? (
        <img
          src={picture}
          alt=""
          onError={() => setBroken(true)}
          className="h-full w-full object-cover"
        />
      ) : (
        <LogoMark label="" className="w-[78%] text-white" />
      )}
    </div>
  );
}

/** Everyone asked, the same closed eye on each: nobody's answer shows, nor whether there is one. */
function Faces({ people, label }: { people: NonNullable<BlindDate["people"]>; label: string }) {
  const shown = people.length > FACES ? people.slice(0, FACES - 1) : people;
  const more = people.length - shown.length;
  const eye = (
    <span className="-mt-2.5 flex rounded-full bg-card p-0.5">
      <span className="flex h-5 w-[26px] items-center justify-center rounded-full bg-foreground">
        <EyeOff className="h-3.5 w-3.5 text-background" />
      </span>
    </span>
  );
  return (
    <div role="img" aria-label={label} className="mt-4 flex gap-3">
      {shown.map((p, i) => (
        <span key={p.profileId} className="flex flex-col items-center">
          <Avatar name={p.name} index={i} size="row" src={p.avatarUrl} />
          <span className="relative">{eye}</span>
        </span>
      ))}
      {more > 0 && (
        <span className="flex flex-col items-center">
          <span className="flex h-10 w-10 items-center justify-center rounded-full bg-secondary text-[0.9375rem] font-semibold text-muted-foreground">
            +{more}
          </span>
          <span className="relative">{eye}</span>
        </span>
      )}
    </div>
  );
}
