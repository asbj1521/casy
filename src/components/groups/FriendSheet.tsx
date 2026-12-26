import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Calendar, CalendarCheck, Plus, Users, UserX } from "lucide-react";

import { eventsQuery } from "@/api/events";
import { friendsQueryKey, removeFriend } from "@/api/groups";
import AskFriendSheet from "@/components/groups/AskFriendSheet";
import Avatar from "@/components/ui/Avatar";
import ConfirmPanel from "@/components/ui/ConfirmPanel";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Sheet from "@/components/ui/Sheet";
import { type Someone, usePeople } from "@/hooks/usePeople";
import { useLang, useT } from "@/i18n/lang";
import { formatLongDate } from "@/lib/format";
import { nextTogether } from "@/lib/myEvents";

/**
 * A friend (#306, #334): who they are, the next thing you do, the groups you are in together
 * and putting them in one more, and what friends see of each other. Removing is asked first.
 */
export default function FriendSheet({
  person,
  open,
  onClose,
}: {
  person: Someone;
  open: boolean;
  onClose: () => void;
}) {
  const t = useT();
  const { lang } = useLang();
  const queryClient = useQueryClient();
  const { userId, groups = [], share, face } = usePeople();
  const { data: events } = useQuery(eventsQuery(userId));
  const [adding, setAdding] = useState(false);
  const [removing, setRemoving] = useState(false);

  const together = groups.filter((g) => g.members.some((m) => m.profileId === person.profileId));
  const next = nextTogether(events ?? [], person.profileId);

  const remove = useMutation({
    mutationFn: () => removeFriend(person.profileId),
    onSuccess: (list) => {
      queryClient.setQueryData(friendsQueryKey(userId), list);
      setRemoving(false);
    },
  });

  // Removed, here or by them: no friend to show.
  const gone = share(person.profileId) !== "on" && !removing;
  useEffect(() => {
    if (open && gone) onClose();
  }, [open, gone, onClose]);

  return (
    <>
      <Sheet open={open} onClose={onClose} title={person.name} closeLabel={t.common.done} hideTitle>
        {/* Up beside Færdig, which stands alone up there. */}
        <div className="-mt-5 flex flex-col items-center gap-3">
          <Avatar
            name={person.name}
            index={face(person).index}
            size="lg"
            src={person.avatarUrl}
            className="h-24 w-24 text-[2.5rem]"
          />
          {/* The sheet has it as its name already. */}
          <p aria-hidden className="break-words text-center text-2xl font-bold text-foreground">
            {person.name}
          </p>
        </div>
        {(next || groups.length > 0) && (
          // A row that leads somewhere leaves this sheet behind.
          <div onClick={(e) => (e.target as HTMLElement).closest("a") && onClose()}>
            <ListGroup>
              {next && (
                <ListRow
                  icon={CalendarCheck}
                  label={next.title}
                  detail={formatLongDate(next.currentDate.start, lang)}
                  to={`/events/${next.id}`}
                />
              )}
              {together.map((g) => (
                <ListRow key={g.id} icon={Users} label={g.name} to={`/groups/${g.id}`} />
              ))}
              {together.length < groups.length && (
                <ListRow
                  icon={Plus}
                  tone="primary"
                  label={t.friends.addToGroup}
                  onClick={() => setAdding(true)}
                />
              )}
            </ListGroup>
          </div>
        )}
        <ListGroup>
          <ListRow
            icon={Calendar}
            label={<span className="whitespace-normal">{t.friendRequest.see}</span>}
            detail={t.friendRequest.seeNever}
          />
          <ListRow
            icon={UserX}
            tone="danger"
            label={t.friends.removeFriend}
            onClick={() => {
              remove.reset();
              setRemoving(true);
            }}
          />
        </ListGroup>
        {removing && (
          <ConfirmPanel
            message={t.friends.removeAsk(person.name)}
            confirmLabel={t.friends.remove}
            busy={remove.isPending}
            error={remove.error?.message}
            onConfirm={() => remove.mutate()}
            onCancel={() => setRemoving(false)}
          />
        )}
      </Sheet>
      <AskFriendSheet person={person} open={adding} onClose={() => setAdding(false)} />
    </>
  );
}
