import { useEffect, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { ChevronRight, Link2 } from "lucide-react";

import type { Friend } from "@/api/groups";
import AddFriendSheet from "@/components/groups/AddFriendSheet";
import { PeopleFound, PersonRow, SearchField } from "@/components/groups/PeopleSearch";
import PersonSheets from "@/components/groups/PersonSheets";
import Avatar from "@/components/ui/Avatar";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup } from "@/components/ui/ListGroup";
import { type Someone, usePeople } from "@/hooks/usePeople";
import { usePeopleSearch } from "@/hooks/usePeopleSearch";
import { usePersonSheets } from "@/hooks/usePersonSheets";
import { useT } from "@/i18n/lang";

/**
 * Venner, a screen in the Profil sheet (#227, #306, #334): a field that finds anyone by name,
 * those waiting for your answer, your friends as faces to tap (FriendSheet), and the people
 * from your groups you aren't friends with. For someone who isn't here, a link to the app
 * (#226). `?from=<id>`, a notification's address, opens that person's question.
 */
export default function FriendsContent() {
  const t = useT();
  const { faces, friends, read, groups, share } = usePeople();
  const search = usePeopleSearch();
  const sheets = usePersonSheets();
  const [linking, setLinking] = useState(false);

  // Once, and only while they still ask.
  const from = useSearchParams()[0].get("from");
  const opened = useRef(false);
  useEffect(() => {
    if (!from || !read || opened.current) return;
    opened.current = true;
    const asking = friends.find((f) => f.profileId === from && f.share === "asks");
    if (asking) sheets.open(asking);
  }, [from, read, friends, sheets]);

  if (!groups) return null; // almost always cached already

  const asking = friends.filter((f) => f.share === "asks");
  const mine = faces.filter((f) => share(f.profileId) === "on");
  const asked = faces.filter((f) => share(f.profileId) === "asked");
  // Only once your friends have been read is anyone known not to be one.
  const others = read ? faces.filter((f) => !share(f.profileId)) : [];
  const list = (title: string, people: Someone[]) =>
    people.length > 0 && (
      <ListGroup title={title}>
        {people.map((p) => (
          <PersonRow key={p.profileId} person={p} onPress={sheets.open} />
        ))}
      </ListGroup>
    );

  return (
    <>
      <SearchField search={search} />
      {search.isOn ? (
        <PeopleFound search={search}>
          {(p) => <PersonRow key={p.profileId} person={p} onPress={sheets.open} />}
        </PeopleFound>
      ) : (
        <>
          {asking.length > 0 && (
            <div className="mt-5 flex flex-col gap-2">
              {asking.map((f) => (
                <Asks key={f.profileId} friend={f} onPress={() => sheets.open(f)} />
              ))}
            </div>
          )}
          {mine.length > 0 ? (
            <ul className="mt-6 grid grid-cols-4 gap-x-2 gap-y-6 large-text:grid-cols-2">
              {mine.map((face) => (
                <li key={face.profileId}>
                  <button
                    type="button"
                    onClick={() => sheets.open(face)}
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
                    <span className="line-clamp-2 w-full break-words text-center">
                      {face.called}
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          ) : (
            read &&
            asking.length === 0 && (
              <p className="mt-12 text-center text-[0.9375rem] text-muted-foreground">
                {t.friends.empty}
              </p>
            )
          )}
          {list(t.share.asked, asked)}
          {list(t.friends.fromGroups, others)}
        </>
      )}
      <div className="sticky bottom-0 mt-auto pt-6">
        <FlowButton onClick={() => setLinking(true)}>
          <Link2 className="h-5 w-5" aria-hidden />
          {t.friends.sendLink}
        </FlowButton>
      </div>

      <AddFriendSheet open={linking} onClose={() => setLinking(false)} />
      <PersonSheets sheets={sheets} />
    </>
  );
}

/** "Alma vil være venner", and the group she wants you in: pressed, what a yes means. */
function Asks({ friend, onPress }: { friend: Friend; onPress: () => void }) {
  const t = useT();
  const { index, called } = usePeople().face(friend);
  const [before, after] = t.friendRequest.wants(called).split(called);
  return (
    <button
      type="button"
      onClick={onPress}
      className="glass-pill flex min-h-16 w-full items-center gap-3 rounded-[1.25rem] px-3.5 py-2.5 text-left text-base text-foreground transition active:scale-[0.98]"
    >
      <Avatar name={friend.name} index={index} size="row" src={friend.avatarUrl} />
      <span className="min-w-0 flex-1">
        {before}
        <b>{called}</b>
        {after}
        {friend.group && (
          <span className="block text-[0.8125rem] text-muted-foreground">
            {t.friendRequest.bringsYou(friend.group.name)}
          </span>
        )}
      </span>
      <ChevronRight className="h-[18px] w-[18px] shrink-0 text-primary" aria-hidden />
    </button>
  );
}
