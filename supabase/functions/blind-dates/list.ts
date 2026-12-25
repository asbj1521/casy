/** The blind dates someone is asked about (#311), as the app shows them. */
import { pictureLinks } from "../_shared/pictures.ts";
import { type Lang, NO_NAME, shownName } from "../_shared/i18n.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";

interface Row {
  blind_id: string;
  answer: string | null;
  blind_dates: {
    group_id: string;
    starts_at: string;
    ends_at: string;
    status: "asking" | "on";
    last_look: string;
    friend_groups: { name: string; picture_path: string | null; group_members: unknown[] };
    blind_date_people: { profile_id: string }[];
  };
}

/**
 * Yours only: `asking` with those who can that day and whether you have
 * answered, never what, or that anybody else has; `on` with how many are, but
 * not who. One you are on is an event of yours, and not here.
 */
export async function listBlindDates(db: Db, me: string, lang: Lang, now = Date.now()) {
  const { data, error } = await db
    .from("blind_date_people")
    .select(
      "blind_id, answer, blind_dates!inner(group_id, starts_at, ends_at, status, last_look, " +
        "friend_groups!inner(name, picture_path, group_members(profile_id)), blind_date_people(profile_id))",
    )
    .eq("profile_id", me)
    .in("blind_dates.status", ["asking", "on"]);
  if (error) throw error;
  const rows = (data as unknown as Row[]).filter(({ blind_dates: b }) =>
    b.status === "asking" ? Date.parse(b.last_look) > now : Date.parse(b.starts_at) > now,
  );
  if (rows.length === 0) return [];

  const onIds = rows.filter((r) => r.blind_dates.status === "on").map((r) => r.blind_id);
  const askedIds = [
    ...new Set(
      rows
        .filter((r) => r.blind_dates.status === "asking")
        .flatMap((r) => r.blind_dates.blind_date_people.map((p) => p.profile_id)),
    ),
  ];
  const [events, people] = await Promise.all([
    onIds.length === 0
      ? { data: [], error: null }
      : db
          .from("event_proposals")
          .select("blind_id, event_invitees(profile_id)")
          .in("blind_id", onIds)
          .eq("status", "scheduled"),
    askedIds.length === 0
      ? { data: [], error: null }
      : db.from("profiles").select("id, display_name, avatar_path").in("id", askedIds),
  ]);
  if (events.error) throw events.error;
  if (people.error) throw people.error;
  const going = new Map(
    (events.data as { blind_id: string; event_invitees: unknown[] }[]).map((e) => [
      e.blind_id,
      e.event_invitees.length,
    ]),
  );
  const profiles = new Map(
    (people.data as { id: string; display_name: string | null; avatar_path: string | null }[]).map(
      (p) => [p.id, p],
    ),
  );
  const links = await pictureLinks(db, [
    ...rows.map((r) => r.blind_dates.friend_groups.picture_path),
    ...[...profiles.values()].map((p) => p.avatar_path),
  ]);
  const link = (path: string | null | undefined) => (path ? (links.get(path) ?? null) : null);

  return rows
    .map(({ blind_id: id, answer, blind_dates: b }) => ({
      id,
      group: {
        id: b.group_id,
        name: b.friend_groups.name,
        pictureUrl: link(b.friend_groups.picture_path),
      },
      start: b.starts_at,
      end: b.ends_at,
      state: b.status,
      ...(b.status === "asking"
        ? {
            answered: answer !== null,
            // Whether all of the group can, for "Alle fem kan".
            everyone: b.blind_date_people.length === b.friend_groups.group_members.length,
            people: b.blind_date_people
              .map(({ profile_id }) => ({
                profileId: profile_id,
                name: shownName(profiles.get(profile_id)?.display_name ?? NO_NAME, lang),
                isYou: profile_id === me,
                avatarUrl: link(profiles.get(profile_id)?.avatar_path),
              }))
              // You last, as in "Ana, Bo og dig".
              .sort((x, y) => Number(x.isYou) - Number(y.isYou) || x.name.localeCompare(y.name)),
          }
        : { going: going.get(id) ?? 0 }),
    }))
    .sort((x, y) => Date.parse(x.start) - Date.parse(y.start));
}
