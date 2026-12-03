import { Navigate } from "react-router-dom";

import { sheetAddress } from "@/lib/profileScreens";

/**
 * Settings' address (#129): the language and light or dark live in a screen
 * of the Profil sheet on the home page (#174), so it leads there.
 */
export default function Settings() {
  return <Navigate to={sheetAddress("settings")} replace />;
}
