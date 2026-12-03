import { Navigate, useParams } from "react-router-dom";

import { sheetAddress } from "@/lib/profileScreens";

/**
 * An invitation by name (/invited/:groupId), where its notification leads:
 * opened as a screen in the Profil sheet (#224, InvitationContent).
 */
export default function Invitation() {
  const { groupId = "" } = useParams();
  return <Navigate to={sheetAddress(`invited/${groupId}`)} replace />;
}
