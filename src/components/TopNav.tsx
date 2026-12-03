import { Link } from "react-router-dom";

import LanguageToggle from "@/components/LanguageToggle";
import PhoneHeader from "@/components/PhoneHeader";
import Wordmark from "@/components/ui/Wordmark";
import { showsComputerAd } from "@/lib/computerAd";

/**
 * The top of a page. On a phone the links are the home page's buttons
 * (HomeBar), so the top is just the logo and, signed out, the language switch
 * (PhoneHeader). A computer sees the app's ad (#270): its help and legal
 * pages keep only the name, home to the ad, and the language switch.
 */
export default function TopNav() {
  if (!showsComputerAd) return <PhoneHeader />;
  return (
    <nav className="flex items-center justify-between gap-2 px-4 py-3 sm:px-6 sm:py-5 lg:px-8">
      <Link to="/" className="flex items-center">
        <Wordmark className="text-xl sm:text-2xl" />
      </Link>
      <LanguageToggle />
    </nav>
  );
}
