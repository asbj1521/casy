/**
 * People in a group who aren't your friends (#334): the server sends when they
 * are busy without saying whose it is. They count in every search like anyone
 * else, and are never shown: no calendar on the pile, no warning about their
 * morning, and no name. An empty name is written as "1 other" (nameList).
 */
import type { BusyInterval, Participant } from "@/types";

const PREFIX = "unnamed:";

export const isUnnamed = (profileId: string): boolean => profileId.startsWith(PREFIX);

/**
 * A participant for each list of times that came without a name. `among` is everyone in the
 * group whose time you can't see: one of them is whose it is.
 */
export function unnamedPeople(
  others: readonly BusyInterval[][],
  among: readonly string[],
): Participant[] {
  return others.map((busy, i) => ({
    profileId: `${PREFIX}${i + 1}`,
    name: "",
    busy,
    among: [...among],
  }));
}
