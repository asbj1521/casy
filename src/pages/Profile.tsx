import ProfileHub from "@/components/profile/ProfileHub";
import { useT } from "@/i18n/lang";
import { useDocumentTitle } from "@/hooks/useDocumentTitle";

/**
 * Your profile: a short hub whose rows open their own screens (ProfileHub,
 * ProfileScreen).
 */
export default function Profile() {
  const t = useT();
  useDocumentTitle(t.nav.profile);
  return <ProfileHub />;
}
