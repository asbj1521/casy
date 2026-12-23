import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Calendar, CalendarCheck, Users } from "lucide-react";

import { eventsQuery } from "@/api/events";
import {
  askToShare,
  type Friend,
  friendsQuery,
  friendsQueryKey,
  groupsQuery,
  removeFriend,
  stopSharing,
} from "@/api/groups";
import type { FriendFace } from "@/components/groups/FriendsContent";
import Avatar from "@/components/ui/Avatar";
import ConfirmPanel from "@/components/ui/ConfirmPanel";
import { ListGroup, ListRow, ListSwitchRow } from "@/components/ui/ListGroup";
import Sheet from "@/components/ui/Sheet";
import { useSignedInUser } from "@/context/auth";
import { useLang, useT } from "@/i18n/lang";
import { formatLongDate } from "@/lib/format";
import { nextTogether } from "@/lib/myEvents";

/**
 * A friend (#306): who they are, whether you share calendars, the groups you are in
 * together and the next thing you do. Stopping and removing are asked first. Someone you
 * share a group with can't be removed: they would be back at the next look.
 */
export default function FriendSheet({
  face,
  open,
  onClose,
  onAnswer,
}: {
  face: FriendFace;
  open: boolean;
  onClose: () => void;
  /** They asked while this was open: their question instead. */
  onAnswer: () => void;
}) {
  const t = useT();
  const { lang } = useLang();
  const userId = useSignedInUser().id;
  const queryClient = useQueryClient();
  const { data: friends } = useQuery(friendsQuery(userId));
  const { data: groups } = useQuery(groupsQuery(userId));
  const { data: events } = useQuery(eventsQuery(userId));
  const [confirming, setConfirming] = useState<"ask" | "stop" | "remove" | null>(null);

  const share = friends?.find((f) => f.profileId === face.profileId)?.share;
  const together = (groups ?? []).filter((g) =>
    g.members.some((m) => m.profileId === face.profileId),
  );
  const next = nextTogether(events ?? [], face.profileId);

  const act = useMutation({
    mutationFn: (what: "ask" | "stop" | "remove"): Promise<Friend[]> =>
      ({ ask: askToShare, stop: stopSharing, remove: removeFriend })[what](face.profileId),
    onSuccess: (list, what) => {
      queryClient.setQueryData(friendsQueryKey(userId), list);
      setConfirming(null);
      if (what === "remove") onClose();
    },
  });
  const confirm = (what: "ask" | "stop" | "remove") => {
    act.reset();
    setConfirming(what);
  };
  const words = {
    ask: { message: t.share.askOne(face.name), label: t.share.ask },
    stop: { message: t.share.stopAsk(face.name), label: t.share.stop },
    remove: {
      message:
        share === "on" ? t.friends.removeSharingAsk(face.name) : t.friends.removeAsk(face.name),
      label: t.friends.remove,
    },
  };

  return (
    <Sheet open={open} onClose={onClose} title={face.name} closeLabel={t.common.done} hideTitle>
      {/* Up beside Færdig, which stands alone up there. */}
      <div className="-mt-5 flex flex-col items-center gap-3">
        <Avatar
          name={face.name}
          index={face.index}
          size="lg"
          src={face.avatarUrl}
          className="h-24 w-24 text-[2.5rem]"
        />
        {/* The sheet has it as its name already. */}
        <p aria-hidden className="break-words text-center text-2xl font-bold text-foreground">
          {face.name}
        </p>
      </div>
      {/* A row that leads somewhere leaves this sheet behind. */}
      <div onClick={(e) => (e.target as HTMLElement).closest("a") && onClose()}>
        <ListGroup>
          {together.length > 0 ? (
            <ListRow
              icon={Calendar}
              label={t.share.sharing}
              detail={together.length === 1 ? t.share.byGroup : t.share.byGroups}
            />
          ) : share === "on" ? (
            <ListSwitchRow
              icon={Calendar}
              label={t.share.sharing}
              detail={t.share.onlyWhen}
              checked
              onChange={() => confirm("stop")}
            />
          ) : (
            <ListRow
              icon={Calendar}
              label={t.share.none}
              value={share === "asked" ? t.share.asked : undefined}
              trailing={
                share !== "asked" && (
                  <button
                    type="button"
                    onClick={share === "asks" ? onAnswer : () => confirm("ask")}
                    className="hit shrink-0 text-[0.9375rem] font-semibold text-primary"
                  >
                    {share === "asks" ? t.share.answer : t.share.ask}
                  </button>
                )
              }
            />
          )}
          {together.map((g) => (
            <ListRow key={g.id} icon={Users} label={g.name} to={`/groups/${g.id}`} />
          ))}
          {next && (
            <ListRow
              icon={CalendarCheck}
              label={next.title}
              detail={formatLongDate(next.currentDate.start, lang)}
              to={`/events/${next.id}`}
            />
          )}
        </ListGroup>
      </div>
      {together.length === 0 && (
        <button
          type="button"
          onClick={() => confirm("remove")}
          className="mt-3.5 min-h-[3.25rem] w-full rounded-2xl border bg-card text-[0.9375rem] font-medium text-red-600 transition-colors active:bg-secondary"
        >
          {t.friends.removeFriend}
        </button>
      )}
      {confirming && (
        <ConfirmPanel
          title={confirming === "ask" ? t.share.title : undefined}
          tone={confirming === "ask" ? "neutral" : "danger"}
          message={words[confirming].message}
          confirmLabel={words[confirming].label}
          busy={act.isPending}
          error={act.error?.message}
          onConfirm={() => act.mutate(confirming)}
          onCancel={() => setConfirming(null)}
        />
      )}
    </Sheet>
  );
}
