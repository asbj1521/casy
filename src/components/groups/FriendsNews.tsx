import { type FormEvent, useId, useState } from "react";
import { Link } from "react-router-dom";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { Calendar, Plus, Search } from "lucide-react";

import { beFound, setDisplayName, type WhoAmI, whoAmIQueryKey } from "@/api/groups";
import PictureButton from "@/components/pictures/PictureButton";
import Avatar from "@/components/ui/Avatar";
import BottomSheet from "@/components/ui/BottomSheet";
import { FIELD, FIELD_LABEL } from "@/components/ui/field";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListRow, Wraps } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useOwnPicture } from "@/hooks/useOwnPicture";
import { type Face, usePeople } from "@/hooks/usePeople";
import type { Messages } from "@/i18n/da";
import { useT } from "@/i18n/lang";
import { MAX_DISPLAY_NAME_LENGTH } from "@/lib/groups";

/** As many faces as there is room for beside each other. */
const FACES = 5;

interface Props {
  whoAmI: WhoAmI;
  /** Something else lies over the month. */
  held: boolean;
  /** Told, or put off because it couldn't be saved. */
  onDone: () => void;
}

/**
 * Told once that people find each other by name (#334), and findable from the moment it is
 * read: what is new for an account from before friends, the name to be found by for a new
 * one. There is one way on, so nothing puts it away but a failure.
 */
export default function FriendsNews({ whoAmI, held, onDone }: Props) {
  const t = useT();
  const words = t.friendsNews;
  const nameId = useId();
  const queryClient = useQueryClient();
  const { userId, faces, share, read, groups } = usePeople();
  // As it was opened: being told changes the answer while the sheet slides away.
  const [before] = useState(whoAmI.beforeFriends === true);
  const [unnamed] = useState(whoAmI.needsName === true);
  const [closing, setClosing] = useState(false);
  const [name, setName] = useState(unnamed ? "" : whoAmI.name);
  const picture = useOwnPicture(userId);
  const mates = faces.filter((f) => share(f.profileId) === "on" && f.groupNames?.length);

  const tell = useMutation({
    mutationFn: async () => {
      if (name.trim() !== whoAmI.name || unnamed) await setDisplayName(name.trim());
      return await beFound();
    },
    onSuccess: () => setClosing(true),
  });
  const missing = !name.trim();

  return (
    <BottomSheet
      open={!closing && !held && (!before || (read && groups !== undefined))}
      onClose={() => setClosing(true)}
      onClosed={() => {
        if (!closing) return;
        // Not before it has slid away: the page takes it down once you are told.
        if (tell.data) queryClient.setQueryData<WhoAmI>(whoAmIQueryKey(userId), tell.data);
        onDone();
      }}
      title={before ? words.title : words.newTitle}
      doneLabel={tell.isError ? t.aiConsent.notNow : undefined}
      busy={!tell.isError}
      onSubmit={(e: FormEvent) => {
        e.preventDefault();
        if (!missing && !tell.isPending) tell.mutate();
      }}
      footer={
        <FlowButton type="submit" disabled={missing} busy={tell.isPending}>
          {words.next}
        </FlowButton>
      }
    >
      {before && mates.length > 0 && (
        <div className="mb-5 text-center">
          <div className="flex justify-center -space-x-3" aria-hidden>
            {mates.slice(0, FACES).map((f) => (
              <Avatar
                key={f.profileId}
                name={f.name}
                index={f.index}
                size="lg"
                src={f.avatarUrl}
                className="h-[64px] w-[64px] text-[26px] ring-2 ring-background"
              />
            ))}
          </div>
          <p className="mt-3 text-balance break-words text-[1.375rem] font-bold leading-tight text-foreground">
            {nowFriends(words, mates)}
          </p>
          <p className="mt-1 text-[0.9375rem] text-muted-foreground">{words.together}</p>
        </div>
      )}
      {!before && (
        <div className="mb-5 mt-1 flex justify-center">
          <PictureButton
            label={whoAmI.avatarUrl ? t.pictures.change : t.pictures.add}
            busy={picture.saving}
            onPicked={picture.pick}
            onError={picture.unreadable}
          >
            <Avatar
              name={name.trim() || whoAmI.name}
              index={0}
              size="lg"
              src={whoAmI.avatarUrl}
              className="h-24 w-24 text-[2.5rem]"
            />
          </PictureButton>
        </div>
      )}
      {picture.error && (
        <Notice tone="error" className="mb-3">
          {picture.error}
        </Notice>
      )}
      {(!before || unnamed) && (
        <div className="mb-4">
          <label htmlFor={nameId} className={FIELD_LABEL}>
            {t.friendRequest.yourName}
          </label>
          <input
            id={nameId}
            type="text"
            autoComplete="name"
            maxLength={MAX_DISPLAY_NAME_LENGTH}
            value={name}
            onChange={(e) => setName(e.target.value)}
            className={FIELD}
          />
        </div>
      )}
      {before && (
        <ListGroup>
          {(
            [
              [Search, words.search, words.searchHow],
              [Plus, words.groups, t.friendRequest.addEachOtherTold],
              [Calendar, words.busy, words.busyCounts],
            ] as const
          ).map(([icon, label, detail]) => (
            <ListRow
              key={label}
              icon={icon}
              label={<Wraps>{label}</Wraps>}
              detail={<Wraps>{detail}</Wraps>}
            />
          ))}
        </ListGroup>
      )}
      <p className="mt-1.5 px-4 text-xs text-muted-foreground">
        {before ? words.blocked : words.newPromise} {t.aiConsent.readMore}{" "}
        <Link to="/privacy" className="underline underline-offset-2 hover:text-foreground">
          {t.aiConsent.privacyLink}
        </Link>
        .
      </p>
      {tell.isError && (
        <Notice tone="error" className="mt-3">
          {tell.error.message}
        </Notice>
      )}
    </BottomSheet>
  );
}

/** "Alma, Bo og 3 andre er nu dine venner": three by name, or two and how many more. */
function nowFriends(words: Messages["friendsNews"], mates: Face[]): string {
  const [a, b, c] = mates.map((f) => f.called);
  if (mates.length === 1) return words.nowOne(a);
  if (mates.length === 2) return words.nowTwo(a, b);
  if (mates.length === 3) return words.nowThree(a, b, c);
  return words.nowMany(a, b, mates.length - 2);
}
