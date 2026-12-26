import { useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";

import { eventsQueryKey } from "@/api/events";
import { groupsQueryKey, type WhoAmI, whoAmIQueryKey } from "@/api/groups";
import { removeAvatar, setAvatar } from "@/api/pictures";

/** Your own profile picture (#187): picked, or taken away, with what to say when it fails. */
export function useOwnPicture(userId: string) {
  const queryClient = useQueryClient();
  // It is in the groups and events lists too: they are fetched again.
  const changed = (avatarUrl: string | null) => {
    queryClient.setQueryData<WhoAmI>(whoAmIQueryKey(userId), (w) => w && { ...w, avatarUrl });
    void queryClient.invalidateQueries({ queryKey: groupsQueryKey(userId) });
    void queryClient.invalidateQueries({ queryKey: eventsQueryKey(userId) });
  };
  const [unreadable, setUnreadable] = useState<string | null>(null);
  const save = useMutation({ mutationFn: setAvatar, onSuccess: changed });
  const drop = useMutation({ mutationFn: removeAvatar, onSuccess: () => changed(null) });
  return {
    pick: (image: string) => {
      setUnreadable(null);
      save.mutate(image);
    },
    unreadable: setUnreadable,
    saving: save.isPending,
    remove: () => drop.mutate(),
    removing: drop.isPending,
    error: unreadable ?? (save.error ?? drop.error)?.message,
  };
}
