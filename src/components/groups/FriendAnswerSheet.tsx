import { useEffect, useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { Calendar, Plus } from "lucide-react";

import { answerFriend, friendsQueryKey, groupsQueryKey, invitationsQueryKey } from "@/api/groups";
import ReportDialog from "@/components/safety/ReportDialog";
import Avatar from "@/components/ui/Avatar";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { type Someone, usePeople } from "@/hooks/usePeople";
import { useOpenRound } from "@/hooks/useOpenRound";
import { useT } from "@/i18n/lang";

interface Props {
  person: Someone;
  open: boolean;
  onClose: () => void;
  /** The group a yes put you in, to open. */
  onJoined?: (groupId: string) => void;
}

/**
 * Somebody wants to be friends (#334): what a yes means, the group it puts you in, and the
 * answer. Whoever asks can be reported and blocked from here.
 */
export default function FriendAnswerSheet(props: Props) {
  // A new round each time it opens: no error from last time.
  return <FriendAnswer key={useOpenRound(props.open)} {...props} />;
}

function FriendAnswer({ person, open, onClose, onJoined }: Props) {
  const t = useT();
  const words = t.friendRequest;
  const queryClient = useQueryClient();
  const { userId, friends, share, face } = usePeople();
  const [reporting, setReporting] = useState(false);
  const { index, called } = face(person);
  const friend = friends.find((f) => f.profileId === person.profileId);
  // As it was shown: gone from the list once answered, while the sheet slides away.
  const [group] = useState(friend?.group);
  // Friends now, but not in the group: said instead of closing.
  const [missed, setMissed] = useState<"full" | "invited" | null>(null);

  const answer = useMutation({
    mutationFn: (yes: boolean) => answerFriend(person.profileId, yes, group?.id),
    onSuccess: async ({ friends: now, joinedId, missed: why }) => {
      // The group known before anyone goes to it.
      if (joinedId) await queryClient.refetchQueries({ queryKey: groupsQueryKey(userId) });
      queryClient.setQueryData(friendsQueryKey(userId), now);
      if (why) {
        setMissed(why);
        void queryClient.invalidateQueries({ queryKey: invitationsQueryKey(userId) });
        return;
      }
      onClose();
      if (joinedId) onJoined?.(joinedId);
    },
    // Gone meanwhile (they took it back, say): the fresh list drops it.
    onError: () => void queryClient.invalidateQueries({ queryKey: friendsQueryKey(userId) }),
  });

  // Blocked from here, or no longer asking: nothing left to answer.
  const gone = share(person.profileId) !== "asks" && !reporting && !answer.isPending && !missed;
  useEffect(() => {
    if (open && gone) onClose();
  }, [open, gone, onClose]);

  return (
    <>
      <Sheet
        open={open}
        onClose={onClose}
        title={words.title}
        closeLabel={t.invite.close}
        busy={answer.isPending}
        footer={
          missed ? undefined : (
            <div className="flex flex-col gap-2">
              <FlowButton
                onClick={() => answer.mutate(true)}
                disabled={answer.isPending}
                busy={answer.isPending && answer.variables}
              >
                {t.friendLink.accept}
              </FlowButton>
              <FlowButton
                quiet
                onClick={() => answer.mutate(false)}
                disabled={answer.isPending}
                busy={answer.isPending && !answer.variables}
              >
                {t.events.noThanks}
              </FlowButton>
            </div>
          )
        }
      >
        <div className="text-center">
          <Avatar
            name={person.name}
            index={index}
            size="lg"
            src={person.avatarUrl}
            className="mx-auto h-28 w-28 text-[2.5rem]"
          />
          <p className="mt-5 break-words text-[1.625rem] font-bold leading-tight text-foreground">
            {missed ? words.friendsNow : words.wants(called)}
          </p>
        </div>
        {group && (
          <ListGroup>
            <ListRow
              leading={<Avatar name={group.name} index={0} size="row" src={group.pictureUrl} />}
              label={
                <Wraps>
                  {missed === "full"
                    ? words.groupFull(group.name)
                    : missed
                      ? words.groupWaits(group.name)
                      : words.joins(group.name)}
                </Wraps>
              }
              detail={
                missed ? undefined : (
                  <Wraps>
                    {[
                      t.counts.members(group.memberCount),
                      group.friends > 0 && words.joinsFriends(group.friends),
                    ]
                      .filter(Boolean)
                      .join(", ")}
                  </Wraps>
                )
              }
            />
          </ListGroup>
        )}
        {!missed && (
          <>
            <ListGroup footnote={t.share.noIsQuiet(called)}>
              <ListRow
                icon={Calendar}
                label={<Wraps>{words.see}</Wraps>}
                detail={<Wraps>{words.seeNever}</Wraps>}
              />
              <ListRow
                icon={Plus}
                label={<Wraps>{words.addEachOther}</Wraps>}
                detail={<Wraps>{words.addEachOtherTold}</Wraps>}
              />
            </ListGroup>
            <button
              type="button"
              onClick={() => setReporting(true)}
              className="mx-auto mt-2 block min-h-11 px-4 text-[0.9375rem] font-medium text-red-600"
            >
              {t.safety.reportOrBlock}
            </button>
          </>
        )}
        {answer.isError && (
          <Notice tone="error" className="mt-2">
            {answer.error.message}
          </Notice>
        )}
      </Sheet>
      <ReportDialog
        open={reporting}
        onClose={() => setReporting(false)}
        blockFirst
        choices={[
          {
            label: person.name,
            target: { kind: "member", memberId: person.profileId },
            person: { id: person.profileId, name: person.name },
          },
        ]}
      />
    </>
  );
}

/** Words of a list row that run over as many lines as they need, rather than being cut. */
function Wraps({ children }: { children: string }) {
  return <span className="whitespace-normal">{children}</span>;
}
