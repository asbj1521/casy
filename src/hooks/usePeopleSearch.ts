import { useEffect, useState } from "react";
import { useQuery } from "@tanstack/react-query";

import { findPeopleQuery } from "@/api/groups";
import { usePeople, type Someone } from "@/hooks/usePeople";
import { nameMatches } from "@/lib/groups";

/** Two letters can be a whole name (Bo, Li); the server says no to the rest that short. */
const FEWEST = 2;
const PAUSE_MS = 350;

/**
 * Looking for people by name (#334), as the app's PeopleSearch: those you know at once, then
 * anyone with an account, a moment after the last letter.
 */
export function usePeopleSearch() {
  const { userId, faces } = usePeople();
  const [text, setText] = useState("");
  const words = text.trim().toLowerCase();
  const [asked, setAsked] = useState("");
  useEffect(() => {
    const timer = setTimeout(() => setAsked(words), PAUSE_MS);
    return () => clearTimeout(timer);
  }, [words]);

  const enough = words.length >= FEWEST;
  const settled = asked === words;
  const { data, error, isPending } = useQuery({
    ...findPeopleQuery(userId, asked),
    enabled: enough && settled,
  });
  const found = enough && settled ? (data ?? []) : [];

  const mutual = new Map(found.map((p) => [p.profileId, p.mutual]));
  const known = faces
    .filter((f) => nameMatches(f.name, words))
    .map((f): Someone => ({ ...f, mutual: mutual.get(f.profileId) }));
  const ids = new Set(known.map((p) => p.profileId));

  return {
    text,
    setText,
    isOn: words !== "",
    looking: enough && (!settled || isPending),
    error: enough && settled ? (error?.message ?? null) : null,
    /** Those you know by that name, then the others found. */
    people: words ? [...known, ...found.filter((p) => !ids.has(p.profileId))] : [],
  };
}

export type PeopleSearch = ReturnType<typeof usePeopleSearch>;
