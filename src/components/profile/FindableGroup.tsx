import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Search } from "lucide-react";

import { setSearchable, type WhoAmI, whoAmIQuery, whoAmIQueryKey } from "@/api/groups";
import { ListGroup, ListSwitchRow } from "@/components/ui/ListGroup";
import { useSignedInUser } from "@/context/auth";
import { useT } from "@/i18n/lang";

/**
 * "Kan findes på navn" (#334), in Settings: off, only people you know find you by name or
 * can ask you to be friends. The switch moves at once, and back if it couldn't be saved.
 */
export default function FindableGroup() {
  const t = useT();
  const queryClient = useQueryClient();
  const userId = useSignedInUser().id;
  const key = whoAmIQueryKey(userId);
  const { data: whoAmI } = useQuery(whoAmIQuery(userId));
  const show = (searchable: boolean) =>
    queryClient.setQueryData<WhoAmI>(key, (old) => old && { ...old, searchable });

  const change = useMutation({
    mutationFn: setSearchable,
    onMutate: async (on) => {
      // An answer from before this would move the switch back.
      await queryClient.cancelQueries({ queryKey: key });
      show(on);
    },
    onSuccess: (answer) => queryClient.setQueryData(key, answer),
    onError: (_, on) => show(!on),
  });

  if (whoAmI?.searchable === undefined) return null;
  return (
    <ListGroup title={t.friends.screenTitle} footnote={t.friends.searchableNote}>
      <ListSwitchRow
        icon={Search}
        label={t.friends.searchable}
        detail={change.error && <span className="text-red-600">{change.error.message}</span>}
        checked={whoAmI.searchable}
        disabled={change.isPending}
        onChange={(on) => change.mutate(on)}
      />
    </ListGroup>
  );
}
