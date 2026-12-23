import { useCallback, useEffect, useId, useRef } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import { addFriend, friendsQueryKey, previewFriend } from "@/api/groups";
import {
  InviteAction,
  InviteBroken,
  InviteLoading,
  InviteShell,
} from "@/components/invite/InviteScreen";
import PhoneSubHeader from "@/components/PhoneSubHeader";
import TopNav from "@/components/TopNav";
import Avatar from "@/components/ui/Avatar";
import FlowButton from "@/components/ui/FlowButton";
import HelpButton from "@/components/ui/HelpButton";
import Notice from "@/components/ui/Notice";
import { useAuth } from "@/context/auth";
import { useT } from "@/i18n/lang";
import { keepFriendYes, takeFriendYes } from "@/lib/friendYes";
import { sheetAddress } from "@/lib/profileScreens";

/**
 * The page a friend link lands on (#226), looking as a group's invite does:
 * who is asking, and the answer. Tapping it is the yes, to sharing calendars too when the
 * link says so (#306), with Kun venner under it. Someone with no account says yes first,
 * signs up, and comes back with `?add` to become friends at once. Only a yes kept in this
 * browser (friendYes) shares: an address with `?add` never does by itself.
 */
export default function FriendLink() {
  const { token = "" } = useParams();
  const { user, loading } = useAuth();
  const t = useT();
  const words = t.friendLink;
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const helpAnchor = useId();
  const [params] = useSearchParams();
  const preview = useQuery({
    queryKey: ["friend-preview", token],
    queryFn: () => previewFriend(token),
    retry: false,
  });
  const friend = preview.data?.friend;
  const shares = preview.data?.shares === true;

  const add = useMutation({
    mutationFn: (share: boolean) => addFriend(token, share),
    onSuccess: (data) => {
      if (user) queryClient.setQueryData(friendsQueryKey(user.id), data.friends);
      navigate(sheetAddress("friends"), { replace: true });
    },
  });

  const { mutate } = add;
  const back = params.has("add");
  const adding = useRef(false);
  useEffect(() => {
    if (!back || !user || !friend || adding.current) return;
    adding.current = true;
    const said = takeFriendYes(token);
    // Signed up in another browser: the page asks again before anything is shared.
    if (said || !shares) mutate(shares && said?.share === true);
  }, [back, user, friend, shares, token, mutate]);

  const yes = useCallback(
    (share: boolean) => {
      if (user) return mutate(share);
      keepFriendYes(token, share);
      const here = `/friend/${encodeURIComponent(token)}?add=1`;
      void navigate(`/sign-in?signup=1&next=${encodeURIComponent(here)}`);
    },
    [user, mutate, token, navigate],
  );
  return (
    <InviteShell header={user ? <PhoneSubHeader back="/" backLabel={t.nav.home} /> : <TopNav />}>
      {preview.isPending || loading ? (
        <InviteLoading />
      ) : !friend ? (
        <InviteBroken title={t.join.broken} body={preview.error?.message ?? ""} />
      ) : (
        <>
          <Avatar
            name={friend.name ?? "?"}
            index={0}
            size="lg"
            src={friend.avatarUrl}
            className="mx-auto h-28 w-28 text-[2.5rem] shadow-sm"
          />
          <h1 className="mt-5 text-[1.75rem] font-bold leading-tight text-foreground">
            {shares
              ? friend.name
                ? words.asksShare(friend.name)
                : words.asksShareAnon
              : friend.name
                ? words.asks(friend.name)
                : words.asksAnon}
          </h1>
          {shares ? (
            // What the yes shares, said before it, never behind a ?.
            <p className="mt-2 text-[0.9375rem] text-foreground">{t.share.promise}</p>
          ) : (
            <p
              id={helpAnchor}
              className="mt-2 flex items-center justify-center gap-2 text-[0.8125rem] text-muted-foreground"
            >
              {words.detail}
              <HelpButton label={words.about} anchorId={helpAnchor}>
                {() => words.promise}
              </HelpButton>
            </p>
          )}
          {!user && <p className="mt-4 text-[0.9375rem] text-foreground">{t.join.whatIsCasy}</p>}
          <div className="mt-8 flex flex-col gap-2">
            <InviteAction
              onClick={() => yes(shares)}
              disabled={add.isPending}
              busy={add.isPending && add.variables === shares}
            >
              {shares ? words.acceptShare : words.accept}
            </InviteAction>
            {shares && (
              <FlowButton
                quiet
                onClick={() => yes(false)}
                disabled={add.isPending}
                busy={add.isPending && !add.variables}
              >
                {words.friendsOnly}
              </FlowButton>
            )}
            {add.isError && (
              <Notice tone="error" bare className="mt-1">
                {add.error.message}
              </Notice>
            )}
          </div>
        </>
      )}
    </InviteShell>
  );
}
