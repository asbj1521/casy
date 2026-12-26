import { useMemo } from "react";
import { useQuery } from "@tanstack/react-query";

import { type Friend, friendsQuery, groupsQuery } from "@/api/groups";
import { useSignedInUser } from "@/context/auth";
import { calledNames, knownPeople } from "@/lib/groups";

/** Somebody as the friends screens show them, whether you know them or found them by name (#334). */
export interface Someone {
  profileId: string;
  name: string;
  avatarUrl?: string | null;
  /** How many friends you have in common, for one found by name. */
  mutual?: number;
  /** The groups you are in together. */
  groupNames?: string[];
}

/** Someone's face: `index` is their colour, `called` the name under it. */
export interface Face extends Someone {
  index: number;
  called: string;
}

/**
 * Everyone you know, as faces by name, and what you are to each other (#334): friends see when
 * each other is busy. `read` is false until your friends have been: before it nobody is known
 * not to be one.
 */
export function usePeople() {
  const userId = useSignedInUser().id;
  const { data: friends } = useQuery(friendsQuery(userId));
  const { data: groups } = useQuery(groupsQuery(userId));
  return useMemo(() => {
    const people = knownPeople(groups ?? [], undefined, friends);
    const called = calledNames(people.map((p) => p.name));
    const faces: Face[] = people.map((p, index) => ({ ...p, index, called: called[index] }));
    const known = new Map(faces.map((f) => [f.profileId, f]));
    const shares = new Map((friends ?? []).map((f) => [f.profileId, f.share]));
    return {
      userId,
      groups,
      friends: friends ?? [],
      read: friends !== undefined,
      faces,
      share: (profileId: string): Friend["share"] => shares.get(profileId),
      /** Their face as in Venner; a stranger's colour goes by who they are. */
      face: (person: Someone): Face =>
        known.get(person.profileId) ?? {
          ...person,
          index: [...person.profileId].reduce((sum, letter) => sum + letter.charCodeAt(0), 0),
          called: calledNames([person.name])[0],
        },
      isKnown: (profileId: string) => known.has(profileId),
    };
  }, [friends, groups, userId]);
}
