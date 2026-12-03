import { Navigate, useParams } from "react-router-dom";

/**
 * The old swipe screen's address (#74), still in push notifications and
 * links sent before #172: a vote is answered over the home page's month now
 * (`/?vote=<id>`, HomeVote).
 */
export default function SwipeDates() {
  const { eventId } = useParams();
  return <Navigate to={`/?vote=${eventId}`} replace />;
}
