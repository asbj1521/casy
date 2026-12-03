import { Navigate, useParams } from "react-router-dom";

/**
 * My events' address (/events, /events/:eventId): Aftaler is a sheet over the
 * home page (#169, EventsSheet), an event a screen in it (#177), so the
 * address leads there.
 */
export default function MyEvents() {
  const { eventId } = useParams();
  return <Navigate to={eventId ? `/?events=${eventId}` : "/?events"} replace />;
}
