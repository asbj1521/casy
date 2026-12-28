import { MapPin, StickyNote } from "lucide-react";

import type { SuggestedEvent } from "@/api/events";
import { useT } from "@/i18n/lang";
import { cn } from "@/lib/utils";

/**
 * An event's place and note (#84) as written, on the card a vote is answered
 * on; they are written on the event's own screen (EventDetails, #340).
 * Nothing at all for an event with neither.
 */
export default function PlaceNote({
  event,
  className,
}: {
  event: SuggestedEvent;
  className?: string;
}) {
  const words = useT().eventDetails;
  if (!event.place && !event.note) return null;
  return (
    <div className={cn("flex flex-col gap-1 text-sm text-foreground", className)}>
      {event.place && (
        <p className="flex items-start gap-1.5">
          <MapPin aria-label={words.place} className="mt-0.5 h-4 w-4 shrink-0 text-primary" />
          <span className="min-w-0 break-words">{event.place}</span>
        </p>
      )}
      {event.note && (
        <p className="flex items-start gap-1.5 text-muted-foreground">
          <StickyNote aria-label={words.note} className="mt-0.5 h-4 w-4 shrink-0" />
          <span className="min-w-0 break-words">{event.note}</span>
        </p>
      )}
    </div>
  );
}
