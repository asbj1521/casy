import PhoneSubHeader from "@/components/PhoneSubHeader";
import TopNav from "@/components/TopNav";
import { useAuth } from "@/context/auth";
import { showsComputerAd } from "@/lib/computerAd";
import { useT } from "@/i18n/lang";

/**
 * The top of a page the profile's lists lead to (the terms, the privacy
 * policy, How it works, Help and contact): signed in, the "‹ Profil" way
 * back, as Your data and Settings have; otherwise (and on a computer, which
 * has no profile, #270) the ordinary top bar. Signed out in the app, the page's own
 * AppBackLink goes back instead.
 */
export default function ProfilePageTop() {
  const t = useT();
  const { user } = useAuth();
  if (user && !showsComputerAd) {
    return <PhoneSubHeader back="/?profile" backLabel={t.nav.profileShort} />;
  }
  return <TopNav />;
}
