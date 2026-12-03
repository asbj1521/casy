import { lazy, Suspense } from "react";
import { Navigate, useLocation, useParams } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { Loader2 } from "lucide-react";

import { adminStatusQuery } from "@/api/adminStatus";
import { whoAmIQuery } from "@/api/groups";
import DeleteAccountSection from "@/components/DeleteAccountSection";
import PasswordSection from "@/components/PasswordSection";
import AppleSignInRow from "@/components/profile/AppleSignInRow";
import { displayName, useSignedInUser } from "@/context/auth";
import { CALENDAR_ACCOUNTS_PATH } from "@/hooks/useCalendarsHome";
import { useT } from "@/i18n/lang";
import { isNativeApp } from "@/lib/nativeApp";
import { sheetAddress, sheetScreenFor } from "@/lib/profileScreens";

/** Admin mode's panel, loaded only when an admin opens it. */
const AdminPanel = lazy(() => import("@/components/AdminPanel"));

/**
 * The phone profile's old screen addresses (/profile/:screen): their screens
 * open inside the Profil sheet on the home page now (#174), so the address
 * leads there, with whatever the link carried.
 */
export default function ProfileScreen() {
  const { screen } = useParams();
  const { search } = useLocation();

  if (screen === "calendars") {
    // Moved to the Calendar tab; old links still arrive.
    return <Navigate to={`${CALENDAR_ACCOUNTS_PATH}${search}`} replace />;
  }
  const key = sheetScreenFor(`/profile/${screen}`);
  return <Navigate to={key ? sheetAddress(key, search) : "/?profile"} replace />;
}

/** Log ind og sikkerhed, in the Profil sheet (#174). */
export function PasswordContent() {
  const user = useSignedInUser();
  const { data: whoAmI } = useQuery(whoAmIQuery(user.id));
  return (
    <>
      <PasswordSection name={whoAmI?.name ?? displayName(user)} titled={false} />
      {/* Apple as a second way in (#245): the app only, the website has no Apple sign-in. */}
      {isNativeApp && <AppleSignInRow />}
    </>
  );
}

/** Slet konto, in the Profil sheet (#174). */
export function AccountContent() {
  return <DeleteAccountSection titled={false} />;
}

/** Admin mode, in the Profil sheet (#174); the server checks every action itself. */
export function AdminContent() {
  const t = useT();
  const user = useSignedInUser();
  const { data: isAdmin } = useQuery(adminStatusQuery(user.id));
  if (!isAdmin) return null;
  return (
    <Suspense
      fallback={
        <p className="mt-4 flex items-center gap-2 text-sm text-muted-foreground">
          <Loader2 className="h-4 w-4 animate-spin" />
          {t.profile.adminOpening}
        </p>
      }
    >
      <AdminPanel youId={user.id} />
    </Suspense>
  );
}
