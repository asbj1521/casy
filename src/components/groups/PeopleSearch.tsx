import type { ReactNode } from "react";
import { Loader2, Search, X } from "lucide-react";

import Avatar from "@/components/ui/Avatar";
import { FIELD } from "@/components/ui/field";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { type Someone, usePeople } from "@/hooks/usePeople";
import type { PeopleSearch } from "@/hooks/usePeopleSearch";
import { useT } from "@/i18n/lang";
import { cn } from "@/lib/utils";

/** "Søg efter navn" (#334): the field with its glass and a cross to clear it. */
export function SearchField({ search }: { search: PeopleSearch }) {
  const t = useT();
  return (
    <div className="relative">
      <Search
        aria-hidden
        className="pointer-events-none absolute left-3.5 top-1/2 h-5 w-5 -translate-y-1/2 text-muted-foreground"
      />
      <input
        type="text"
        inputMode="search"
        enterKeyHint="search"
        autoComplete="off"
        autoCorrect="off"
        autoCapitalize="words"
        value={search.text}
        onChange={(e) => search.setText(e.target.value)}
        // In an invite's sheet, which is a form: looking sends nothing.
        onKeyDown={(e) => e.key === "Enter" && e.preventDefault()}
        placeholder={t.friends.search}
        aria-label={t.friends.search}
        className={cn(FIELD, "px-11")}
      />
      {search.text && (
        <button
          type="button"
          onClick={() => search.setText("")}
          aria-label={t.friends.clearSearch}
          className="absolute right-0 top-0 flex h-12 w-11 items-center justify-center text-muted-foreground"
        >
          <X className="h-4 w-4" />
        </button>
      )}
    </div>
  );
}

/** Under the field while something is written: those found, that they are on their way, or nobody. */
export function PeopleFound({
  search,
  except,
  children,
}: {
  search: PeopleSearch;
  /** Left out: those in the group already. */
  except?: Set<string>;
  children: (person: Someone, i: number) => ReactNode;
}) {
  const t = useT();
  const people = search.people.filter((p) => !except?.has(p.profileId));
  return (
    <>
      {people.length > 0 && <ListGroup className="mt-3">{people.map(children)}</ListGroup>}
      {search.error ? (
        <Notice tone="error" bare className="mt-3">
          {search.error}
        </Notice>
      ) : search.looking ? (
        <Loader2 className="mx-auto mt-4 h-5 w-5 animate-spin text-muted-foreground" aria-hidden />
      ) : (
        people.length === 0 && (
          <p className="mt-6 text-center text-[0.9375rem] text-muted-foreground">
            {t.friends.searchNone}
          </p>
        )
      )}
    </>
  );
}

/** What pressing a row does, at its end: looks like a small glass button; the row is what is pressed. */
export function RowPill({ children }: { children: string }) {
  return (
    <span className="glass-pill flex h-9 shrink-0 items-center rounded-full px-3.5 text-[0.9375rem] font-semibold text-primary">
      {children}
    </span>
  );
}

/**
 * Somebody in a list, and at the end what you are to each other: Ven, Spurgt, or the way to
 * become friends. The whole row is the button.
 */
export function PersonRow({
  person,
  detailed = true,
  mine = false,
  onPress,
}: {
  person: Someone;
  /** Under the name: the friends you have in common, or your groups together. */
  detailed?: boolean;
  /** In the list of your friends, where "Ven" would be on every row: a chevron instead. */
  mine?: boolean;
  onPress: (person: Someone) => void;
}) {
  const t = useT();
  const { share, face } = usePeople();
  const now = share(person.profileId);
  const said = person.mutual ? t.friends.mutual(person.mutual) : person.groupNames?.join(", ");
  return (
    <ListRow
      leading={
        <Avatar name={person.name} index={face(person).index} size="row" src={person.avatarUrl} />
      }
      label={<span className="whitespace-normal break-words">{person.name}</span>}
      detail={(detailed && said) || undefined}
      value={
        now === "asked" ? t.share.asked : now === "on" && !mine ? t.friends.isFriend : undefined
      }
      onClick={() => onPress(person)}
      // While you wait for their answer, it can be taken back.
      chevron={now === "asked" || mine}
      trailing={
        (now === "asks" || !now) && <RowPill>{now ? t.share.answer : t.friends.add}</RowPill>
      }
    />
  );
}
