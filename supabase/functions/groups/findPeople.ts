/**
 * Finding people by name (#334), to ask them to be friends. The rules are the
 * database's (`find_people`, the find_people migration): how many letters, who can be
 * found and by which name, blocks both ways, and a day's searches. Nothing here says
 * that someone was left out, or why.
 */
import { type Share, sharesOf } from "../_shared/calendarShares.ts";
import { HttpError } from "../_shared/http.ts";
import { pictureLinks } from "../_shared/pictures.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";
import { cleanText } from "../_shared/text.ts";

/** Few enough that it is no list of everyone: a longer name finds the one meant. */
export const MAX_FOUND = 10;
/** A search is asked for as the name is written, so one person found is a few of them. */
export const MAX_SEARCHES_PER_DAY = 200;
/** Longer than any name (MAX_DISPLAY_NAME_LENGTH), in case more is pasted. */
const MAX_QUERY_LENGTH = 60;

export interface FoundPerson {
  profileId: string;
  name: string;
  avatarUrl: string | null;
  /** How many friends you have in common. */
  mutual: number;
  /** You are friends, you have asked, or they are asking you; left out when there is neither. */
  share?: Share;
}

export async function findPeople(db: Db, me: string, raw: unknown): Promise<FoundPerson[]> {
  const query = cleanText(raw, MAX_QUERY_LENGTH);
  if (!query) return [];
  const [found, shares] = await Promise.all([
    db.rpc("find_people", {
      p_me: me,
      p_query: query,
      p_limit: MAX_FOUND,
      p_per_day: MAX_SEARCHES_PER_DAY,
    }),
    sharesOf(db, me),
  ]);
  if (found.error?.code === "PT429") {
    throw new HttpError(429, "You have searched for a lot of people today. Try again tomorrow.");
  }
  if (found.error) throw found.error;
  const people = found.data as {
    profile_id: string;
    display_name: string;
    avatar_path: string | null;
    mutual: number;
  }[];
  const pictures = await pictureLinks(
    db,
    people.map((p) => p.avatar_path),
  );
  return people.map((p) => {
    const share = shares.get(p.profile_id);
    return {
      profileId: p.profile_id,
      name: p.display_name,
      avatarUrl: (p.avatar_path && pictures.get(p.avatar_path)) || null,
      mutual: p.mutual,
      ...(share ? { share } : {}),
    };
  });
}

/** They have been told that anyone can find them by name: from now on they can be. */
export async function beFound(db: Db, me: string): Promise<void> {
  const { error } = await db
    .from("profiles")
    .update({ findable_since: new Date().toISOString(), before_friends: false })
    .eq("id", me)
    .is("findable_since", null);
  if (error) throw error;
}

/** Their switch in Settings: off, only people they know find them by name or can ask them. */
export async function setSearchable(db: Db, me: string, on: boolean): Promise<void> {
  const { error } = await db.from("profiles").update({ searchable: on }).eq("id", me);
  if (error) throw error;
}
