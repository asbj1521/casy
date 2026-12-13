export interface EventPriority {
  start_at: string;
  end_at: string;
  priority: string;
}

export const levels = new Set(["free", "skip", "normal", "never"]);

export function eventKey(start: string, end: string) {
  return Date.parse(start) + "/" + Date.parse(end);
}

// A cache row id changes on sync. Match only a unique span on the same
// calendar. Two indistinguishable events must never be freed together.
export function overrides(rows: EventPriority[]) {
  return new Map(rows.map((r) => [eventKey(r.start_at, r.end_at), r.priority]));
}

export function duplicates(rows: { source_id: string; start_at: string; end_at: string }[]) {
  const seen = new Set<string>();
  const repeated = new Set<string>();
  for (const r of rows) {
    const key = r.source_id + "/" + eventKey(r.start_at, r.end_at);
    if (seen.has(key)) repeated.add(key);
    seen.add(key);
  }
  return repeated;
}

export function priorityFor(
  source: string,
  start: string,
  end: string,
  choices: Map<string, string> | undefined,
  repeated: Set<string>,
) {
  const key = eventKey(start, end);
  return repeated.has(source + "/" + key) ? undefined : choices?.get(key);
}
