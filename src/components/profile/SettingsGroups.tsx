import AppearanceGroup from "@/components/profile/AppearanceGroup";
import FindableGroup from "@/components/profile/FindableGroup";
import LanguageGroup from "@/components/profile/LanguageGroup";
import NotificationsGroup from "@/components/profile/NotificationsGroup";

/**
 * What Casy looks like to you (#129): language, and appearance (light, dark or
 * the system's, website only), whether you can be found by name (#334), and in the app which notifications to get (#139).
 * A screen of its own on a phone (/profile/settings), a section of the profile
 * page on a computer.
 */
export default function SettingsGroups() {
  return (
    <>
      <LanguageGroup />
      <AppearanceGroup />
      <FindableGroup />
      <NotificationsGroup />
    </>
  );
}
