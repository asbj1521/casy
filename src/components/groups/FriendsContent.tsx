import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ChevronRight, UserPlus } from "lucide-react";

import { answerShare, type Friend, friendsQuery, friendsQueryKey, groupsQuery } from "@/api/groups";
import AddFriendSheet from "@/components/groups/AddFriendSheet";
import FriendSheet from "@/components/groups/FriendSheet";
import { InviteAction } from "@/components/invite/InviteScreen";
import Avatar from "@/components/ui/Avatar";
import FlowButton from "@/components/ui/FlowButton";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { useSignedInUser } from "@/context/auth";
import { useOpenRound } from "@/hooks/useOpenRound";
import { useT } from "@/i18n/lang";
import { calledNames, knownPeople } from "@/lib/groups";

/** Someone in Venner: `index` is their colour, the same wherever they are shown there. */
export interface FriendFace {
  profileId: string;
  name: string;
  avatarUrl?: string | null;
  index: number;
}

/**
 * Your friends, a screen in a phone's Profil sheet (#227, #306): everyone you share a
 * group with or once did, as faces to tap (FriendSheet). A friend who asks to share
 * calendars is a capsule over them until you answer; "Tilføj en ven" sends a link (#226).
 */
export default function FriendsContent() {
  const t = useT();
  const userId = useSignedInUser().id;
  const { data: friends } = useQuery(friendsQuery(userId));
  const { data: groups } = useQuery(groupsQuery(userId));
  const [adding, setAdding] = useState(false);
  // Kept while its sheet slides away.
  const [opened, setOpened] = useState<{ face: FriendFace; open: boolean } | null>(null);
  const [answering, setAnswering] = useState<{ face: FriendFace; open: boolean } | null>(null);
  if (!groups) return null; // almost always cached already

  const people = knownPeople(groups, undefined, friends);
  const called = calledNames(people.map((p) => p.name));
  const asking = new Set(
    (friends ?? []).filter((f) => f.share === "asks").map((f: Friend) => f.profileId),
  );
  const faces = people.map((p, index) => ({
    profileId: p.profileId,
    name: p.name,
    avatarUrl: p.avatarUrl,
    index,
    called: called[index],
  }));

  return (
    <>
      {faces
        .filter((f) => asking.has(f.profileId))
        .map((face) => (
          <button
            key={face.profileId}
            type="button"
            onClick={() => setAnswering({ face, open: true })}
            className="glass-pill mb-2 flex min-h-14 w-full items-center gap-3 rounded-full py-2 pl-2 pr-4 text-left text-base text-foreground transition active:scale-[0.98]"
          >
            <Avatar name={face.name} index={face.index} size="row" src={face.avatarUrl} />
            <span className="min-w-0 flex-1">{t.share.wantsTo(<b>{face.called}</b>)}</span>
            <ChevronRight className="h-[18px] w-[18px] shrink-0 text-primary" aria-hidden />
          </button>
        ))}
      {faces.length === 0 ? (
        <p className="mt-12 text-center text-[0.9375rem] text-muted-foreground">
          {t.friends.empty}
        </p>
      ) : (
        <ul className="mt-5 grid grid-cols-4 gap-x-2 gap-y-6 pb-6 large-text:grid-cols-2">
          {faces
            .filter((f) => !asking.has(f.profileId))
            .map((face) => (
              <li key={face.profileId}>
                <button
                  type="button"
                  onClick={() => setOpened({ face, open: true })}
                  aria-label={face.name}
                  className="flex w-full flex-col items-center gap-[7px] text-sm font-medium text-foreground transition active:scale-[0.96]"
                >
                  <Avatar
                    name={face.name}
                    index={face.index}
                    size="lg"
                    src={face.avatarUrl}
                    className="h-[68px] w-[68px] text-[1.75rem]"
                  />
                  <span className="line-clamp-2 w-full break-words text-center">{face.called}</span>
                </button>
              </li>
            ))}
        </ul>
      )}
      <div className="sticky bottom-0 mt-auto pt-2">
        <FlowButton onClick={() => setAdding(true)}>
          <UserPlus className="h-5 w-5" aria-hidden />
          {t.friendLink.add}
        </FlowButton>
      </div>

      <AddFriendSheet open={adding} onClose={() => setAdding(false)} />
      {opened && (
        <FriendSheet
          key={opened.face.profileId}
          face={opened.face}
          open={opened.open}
          onClose={() => setOpened({ ...opened, open: false })}
          onAnswer={() => setAnswering({ face: opened.face, open: true })}
        />
      )}
      {answering && (
        <ShareAnswerSheet
          face={answering.face}
          open={answering.open}
          onClose={() => setAnswering({ ...answering, open: false })}
        />
      )}
    </>
  );
}

/** A friend asks to share calendars (#306): what a yes means for you both, and the answer. */
function ShareAnswerSheet(props: { face: FriendFace; open: boolean; onClose: () => void }) {
  // A new round each time it opens: no error from last time.
  return <ShareAnswer key={useOpenRound(props.open)} {...props} />;
}

function ShareAnswer({
  face,
  open,
  onClose,
}: {
  face: FriendFace;
  open: boolean;
  onClose: () => void;
}) {
  const t = useT();
  const userId = useSignedInUser().id;
  const queryClient = useQueryClient();
  const answer = useMutation({
    mutationFn: (yes: boolean) => answerShare(face.profileId, yes),
    onSuccess: (list) => {
      queryClient.setQueryData(friendsQueryKey(userId), list);
      onClose();
    },
    // Gone meanwhile (they removed you, say): the fresh list drops it.
    onError: () => void queryClient.invalidateQueries({ queryKey: friendsQueryKey(userId) }),
  });

  return (
    <Sheet
      open={open}
      onClose={onClose}
      title={t.share.title}
      closeLabel={t.common.cancel}
      busy={answer.isPending}
    >
      <div className="py-2 text-center">
        <Avatar
          name={face.name}
          index={face.index}
          size="lg"
          src={face.avatarUrl}
          className="mx-auto h-28 w-28 text-[2.5rem]"
        />
        <p className="mt-5 text-[1.375rem] font-bold leading-tight text-foreground">
          {t.share.wants(face.name)}
        </p>
        <p className="mt-2 text-[0.9375rem] text-foreground">{t.share.promise}</p>
        <div className="mt-8 flex flex-col gap-2">
          <InviteAction
            onClick={() => answer.mutate(true)}
            disabled={answer.isPending}
            busy={answer.isPending && answer.variables}
          >
            {t.share.title}
          </InviteAction>
          <FlowButton
            quiet
            onClick={() => answer.mutate(false)}
            disabled={answer.isPending}
            busy={answer.isPending && !answer.variables}
          >
            {t.events.noThanks}
          </FlowButton>
          {answer.isError && (
            <Notice tone="error" bare className="mt-1">
              {answer.error.message}
            </Notice>
          )}
          <p className="mt-1 text-xs text-muted-foreground">{t.share.noIsQuiet(face.name)}</p>
        </div>
      </div>
    </Sheet>
  );
}
