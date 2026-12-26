import { useMutation, useQueryClient } from "@tanstack/react-query";

import { friendsQueryKey, takeBackAsk } from "@/api/groups";
import ConfirmPanel from "@/components/ui/ConfirmPanel";
import { type Someone, usePeople } from "@/hooks/usePeople";
import { useT } from "@/i18n/lang";

/** Taking back a friend request nobody has answered yet (#334), asked first. */
export default function TakeBackAsk({ person, onClose }: { person: Someone; onClose: () => void }) {
  const words = useT().friendRequest;
  const queryClient = useQueryClient();
  const { userId } = usePeople();
  const takeBack = useMutation({
    mutationFn: () => takeBackAsk(person.profileId),
    onSuccess: (friends) => {
      queryClient.setQueryData(friendsQueryKey(userId), friends);
      onClose();
    },
    // They have just said yes, say: the fresh list shows it.
    onError: () => void queryClient.invalidateQueries({ queryKey: friendsQueryKey(userId) }),
  });
  return (
    <ConfirmPanel
      message={words.takeBackAsk(person.name)}
      confirmLabel={words.takeBack}
      busy={takeBack.isPending}
      error={takeBack.error?.message}
      onConfirm={() => takeBack.mutate()}
      onCancel={onClose}
    />
  );
}
