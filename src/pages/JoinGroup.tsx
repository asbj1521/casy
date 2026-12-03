import { useEffect, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";

import {
  GetTheApp,
  InviteAction,
  InviteBroken,
  InviteDetails,
  InviteLoading,
  InviteShell,
  OpenInApp,
} from "@/components/invite/InviteScreen";
import PhoneSubHeader from "@/components/PhoneSubHeader";
import Notice from "@/components/ui/Notice";
import { groupsQueryKey } from "@/api/groups";
import { useAuth } from "@/context/auth";
import { useLinkInvite } from "@/hooks/useLinkInvite";
import { useNativeScreenKnown } from "@/hooks/useNativeScreen";
import { useNativeSheet } from "@/hooks/useNativeSheet";
import { askForPush } from "@/lib/pushAsk";
import { useT } from "@/i18n/lang";
import { fromDoorUrl, inviteLinkUrl } from "@/lib/appLinks";
import { insideChatBrowser, onIPhoneBrowser } from "@/lib/iphoneBrowser";
import { sheetAddress } from "@/lib/profileScreens";
import TopNav from "@/components/TopNav";

/**
 * The page an invite link lands on.
 *
 * It answers the question anyone following a link from a chat actually has:
 * what am I joining, and who else is in it? That much is shown before signing
 * in, because asking someone to hand over an account to see what they were
 * sent is backwards. Only who made the link, the name, what the group is for,
 * its picture (or the maker's) and the number of members are revealed, and only to whoever already holds
 * the link. A friend following it may never have heard of Casy, so signed out
 * it says in one line what Casy is (#211).
 *
 * Joining itself needs an account, since a member with no account is nobody.
 * The sign-in page is told to come back here, so the link keeps working
 * through the detour. It is the one invite page (#224).
 */
export default function JoinGroup() {
  const { token = "" } = useParams();
  // The app's own page (#282), when it has one: nothing of the page's shows meanwhile.
  const native = useNativeScreenKnown("join");
  const [nativeFailed, setNativeFailed] = useState(false);
  if (native && !nativeFailed)
    return <NativeJoin token={token} onFailed={() => setNativeFailed(true)} />;
  if (native === null) return <main className="min-h-dvh bg-background" />;
  return <PhoneJoin token={token} />;
}

/**
 * The invite's page when the app draws it (#282): it previews and joins by
 * itself, and hands back where to go next, which the page follows as its own
 * buttons would.
 */
function NativeJoin({ token, onFailed }: { token: string; onFailed: () => void }) {
  const { user, loading } = useAuth();
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const [params] = useSearchParams();
  const here = `/join/${encodeURIComponent(token)}`;
  useNativeSheet(
    "join",
    !loading,
    ({ joined, group, signUp, next }) => {
      if (joined) {
        // The groups changed: asked again, then home, and the moment to offer notifications (#139).
        if (user) void queryClient.invalidateQueries({ queryKey: groupsQueryKey(user.id) });
        void navigate("/", { replace: true });
        askForPush("joined");
      } else if (group) void navigate(sheetAddress(`groups/${group}`));
      else if (signUp)
        void navigate(`/sign-in?signup=1&next=${encodeURIComponent(`${here}?join=1`)}`);
      else void navigate(next ?? "/");
    },
    onFailed,
    // Back from making an account, having said yes before (`?join=1`): joined at once.
    () => ({ token, signedIn: !!user, autoJoin: params.has("join") }),
  );
  return <main className="min-h-dvh bg-background" />;
}

/** A link on the one invite page (#224). */
function PhoneJoin({ token }: { token: string }) {
  const t = useT();
  const { user, loading, preview, invited, alreadyIn, join, here } = useLinkInvite(token);
  // Back from signing up: they already said yes before the detour, so they are in.
  const [params] = useSearchParams();
  const said = params.has("join");
  // The door into the app (#257, lib/appLinks.ts): here because the app
  // didn't open by itself on the way; its one button tries once more, from
  // this other site.
  const door = params.has("door");
  // Back from the door, still in a browser: the app is not on the phone, is
  // too old to know the door, or this browser hands nothing on.
  const noApp = params.has("noapp") && onIPhoneBrowser && !user;
  // On an iPhone the profile is made in the app (#277): the App Store is the
  // one way on, and joining in the browser is for Android, behind its own question.
  const [android, setAndroid] = useState(false);
  const toAppStore = onIPhoneBrowser && !user && !android;
  const joining = useRef(false);
  useEffect(() => {
    if (!said || !user || loading || !invited || alreadyIn || joining.current) return;
    joining.current = true;
    join.mutate();
  }, [said, user, loading, invited, alreadyIn, join]);
  return (
    <InviteShell
      // A signed-in phone has no other way home from here (#169): the app has no header.
      header={user ? <PhoneSubHeader back="/" backLabel={t.nav.home} /> : <TopNav />}
    >
      {preview.isPending || loading ? (
        <InviteLoading />
      ) : !invited ? (
        <InviteBroken
          title={t.join.broken}
          body={t.join.brokenBody(preview.error?.message ?? "")}
        />
      ) : (
        <InviteDetails
          invite={invited}
          note={
            door
              ? undefined
              : alreadyIn
                ? t.join.alreadyIn
                : toAppStore
                  ? t.join.inTheApp
                  : noApp
                    ? insideChatBrowser
                      ? t.join.noAppInside
                      : t.join.noApp
                    : !user
                      ? t.join.whatIsCasy
                      : undefined
          }
        >
          {door ? (
            <>
              <InviteAction href={fromDoorUrl(here)}>{t.join.openInApp}</InviteAction>
              <a
                href={inviteLinkUrl(here)}
                className="hit mx-auto mt-3 text-[0.9375rem] font-semibold text-primary"
              >
                {t.join.stayInBrowser}
              </a>
            </>
          ) : alreadyIn ? (
            // Into the group itself (#244), in the Profil sheet as everywhere on a phone.
            <InviteAction to={sheetAddress(`groups/${invited.id}`)}>{t.join.toGroup}</InviteAction>
          ) : user ? (
            <>
              <InviteAction onClick={() => join.mutate()} busy={join.isPending}>
                {t.join.joinGroup}
              </InviteAction>
              {join.isError && (
                <Notice tone="error" bare className="mt-1">
                  {join.error.message}
                </Notice>
              )}
            </>
          ) : toAppStore ? (
            <>
              <GetTheApp path={here} big />
              <button
                type="button"
                onClick={() => setAndroid(true)}
                className="hit mx-auto mt-4 text-[0.875rem] text-muted-foreground"
              >
                {t.join.onAndroid}
              </button>
            </>
          ) : (
            <>
              <InviteAction to={`/sign-in?signup=1&next=${encodeURIComponent(`${here}?join=1`)}`}>
                {t.join.joinGroup}
              </InviteAction>
              {/* Tried already when back from the door. */}
              {!noApp && <OpenInApp path={here} />}
              <GetTheApp path={here} />
            </>
          )}
        </InviteDetails>
      )}
    </InviteShell>
  );
}
