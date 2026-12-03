import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import {
  primaryCalendarQuery,
  updatePrimaryCalendar,
  type CalendarConnectionStatus,
} from "@/api/calendars";
import PrimaryCalendarPicker from "@/components/PrimaryCalendarPicker";
import { ListGroup, ListRow, ListSwitchRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useSignedInUser } from "@/context/auth";
import { useT } from "@/i18n/lang";
import { primaryOptions } from "@/lib/primaryCalendar";

/**
 * The profile page's primary calendar setting: which calendar Casy adds
 * agreed events to (PrimaryCalendarPicker, as on My calendar), and whether
 * it does so automatically.
 */
export default function PrimaryCalendarCard({
  connections,
}: {
  /** The profile page's calendar status; undefined while it loads. */
  connections: CalendarConnectionStatus[] | undefined;
}) {
  const t = useT();
  const words = t.primaryCalendar;
  const user = useSignedInUser();
  const queryClient = useQueryClient();
  const { data: primary } = useQuery(primaryCalendarQuery(user.id));

  const autoAdd = useMutation({
    mutationFn: (on: boolean) => updatePrimaryCalendar(queryClient, user.id, { autoAdd: on }),
  });

  const list = connections ?? [];
  const groups = primaryOptions(list, primary?.calendarId ?? null);
  const hasApple = list.some((c) => c.provider === "apple" && c.status === "connected");

  // A phone (#153): a grouped list like the rest of the screen, no star,
  // the explanation as its footnote. A computer's card is as it was.
  return (
    <>
      <ListGroup footnote={words.introShort}>
        {connections && groups.length === 0 ? (
          <ListRow label={hasApple ? words.waitingForSync : words.noWritable} />
        ) : (
          <>
            <li className="px-4 py-3">
              <PrimaryCalendarPicker connections={connections} />
            </li>
            <ListSwitchRow
              label={words.autoAdd}
              detail={primary ? words.autoAddShort : words.autoAddNeedsPrimary}
              checked={!!primary?.autoAdd}
              disabled={!primary || autoAdd.isPending}
              onChange={(on) => {
                autoAdd.reset();
                autoAdd.mutate(on);
              }}
            />
          </>
        )}
      </ListGroup>
      {autoAdd.error && (
        <Notice tone="error" bare className="mt-2">
          {autoAdd.error.message}
        </Notice>
      )}
    </>
  );
}
