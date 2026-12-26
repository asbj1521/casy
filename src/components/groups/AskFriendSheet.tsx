import { useId, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import {
  askToBeFriends,
  friendsQueryKey,
  groupsQueryKey,
  setDisplayName,
  type WhoAmI,
  whoAmIQuery,
  whoAmIQueryKey,
} from "@/api/groups";
import Avatar from "@/components/ui/Avatar";
import { FIELD, FIELD_LABEL } from "@/components/ui/field";
import FlowButton from "@/components/ui/FlowButton";
import { ListGroup, ListPickRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import Sheet from "@/components/ui/Sheet";
import { type Someone, usePeople } from "@/hooks/usePeople";
import { useOpenRound } from "@/hooks/useOpenRound";
import { useT } from "@/i18n/lang";
import { MAX_DISPLAY_NAME_LENGTH } from "@/lib/groups";

interface Props {
  person: Someone;
  open: boolean;
  onClose: () => void;
}

/**
 * Asking somebody to be friends (#334), with one of your groups along if you like: one yes to
 * both. For a friend, only which group to put them in, where they are at once.
 */
export default function AskFriendSheet(props: Props) {
  // A new round each time it opens: no group picked, no error from last time.
  return <AskFriend key={useOpenRound(props.open)} {...props} />;
}

function AskFriend({ person, open, onClose }: Props) {
  const t = useT();
  const words = t.friendRequest;
  const queryClient = useQueryClient();
  const nameId = useId();
  const { userId, groups = [], share, face, isKnown } = usePeople();
  const { data: whoAmI } = useQuery(whoAmIQuery(userId));
  const [picked, setPicked] = useState<string | null>(null);
  const [name, setName] = useState("");
  // What it was opened as: a yes that lands meanwhile doesn't change the words.
  const [isFriend] = useState(share(person.profileId) === "on");
  const { index, called } = face(person);
  const theirsNot = groups.filter((g) => !g.members.some((m) => m.profileId === person.profileId));
  // A stranger is asked by a name, never by the start of an email address.
  const needsName = whoAmI?.needsName === true && !isKnown(person.profileId);

  const ask = useMutation({
    mutationFn: async () => {
      if (needsName) {
        const { name: saved } = await setDisplayName(name.trim());
        queryClient.setQueryData<WhoAmI>(
          whoAmIQueryKey(userId),
          (w) => w && { ...w, name: saved, unnamed: false, needsName: false },
        );
      }
      return await askToBeFriends(person.profileId, picked ?? undefined);
    },
    onSuccess: (friends) => {
      queryClient.setQueryData(friendsQueryKey(userId), friends);
      if (picked) void queryClient.invalidateQueries({ queryKey: groupsQueryKey(userId) });
      onClose();
    },
  });
  const missing = isFriend ? !picked : needsName && !name.trim();

  return (
    <Sheet
      open={open}
      onClose={onClose}
      title={isFriend ? t.friends.addToGroup : words.askTitle}
      closeLabel={t.common.cancel}
      busy={ask.isPending}
      onSubmit={(e) => {
        e.preventDefault();
        if (!missing && !ask.isPending) ask.mutate();
      }}
      footer={
        <FlowButton type="submit" disabled={missing} busy={ask.isPending}>
          {isFriend ? words.add(called) : words.ask(called)}
        </FlowButton>
      }
    >
      <div className="text-center">
        <Avatar
          name={person.name}
          index={index}
          size="lg"
          src={person.avatarUrl}
          className="mx-auto h-24 w-24 text-[2.5rem]"
        />
        <p className="mt-3 break-words text-2xl font-bold text-foreground">{person.name}</p>
        {!!person.mutual && (
          <p className="mt-0.5 text-[0.9375rem] text-muted-foreground">
            {t.friends.mutual(person.mutual)}
          </p>
        )}
      </div>
      {needsName && (
        <div className="mt-6">
          <label htmlFor={nameId} className={FIELD_LABEL}>
            {words.yourName}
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
          <p className="mt-1.5 px-4 text-xs text-muted-foreground">{words.yourNameHelp(called)}</p>
        </div>
      )}
      {theirsNot.length > 0 && (
        <ListGroup title={words.bringAlong}>
          {theirsNot.map((g, i) => (
            <ListPickRow
              key={g.id}
              type="checkbox"
              checked={picked === g.id}
              onChange={() => setPicked(picked === g.id ? null : g.id)}
              leading={<Avatar name={g.name} index={i} size="row" src={g.pictureUrl} />}
              label={g.name}
              detail={t.counts.members(g.members.length)}
            />
          ))}
        </ListGroup>
      )}
      <p className={`px-4 text-xs text-muted-foreground ${theirsNot.length ? "mt-1.5" : "mt-4"}`}>
        {isFriend ? words.addPromise(called) : words.promise(called)}
      </p>
      {ask.isError && (
        <Notice tone="error" className="mt-3">
          {ask.error.message}
        </Notice>
      )}
    </Sheet>
  );
}
