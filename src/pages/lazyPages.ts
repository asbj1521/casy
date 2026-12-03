/**
 * The pages loaded on demand, one loader each. The same function lazy-loads a
 * page for its route (App.tsx) and warms it early, when a link to it is
 * hovered or a card is about to fly there, so both always fetch one chunk.
 */
export const loadPage = {
  // What a computer sees instead of the website (#270), and the QR code's address.
  computerAd: () => import("@/pages/ComputerAd"),
  appLink: () => import("@/pages/AppLink"),
  profile: () => import("@/pages/Profile"),
  calendarOverview: () => import("@/pages/CalendarOverview"),
  phoneCalendar: () => import("@/components/calendarView/PhoneCalendar"),
  calendarAccounts: () => import("@/pages/CalendarAccounts"),
  myEvents: () => import("@/pages/MyEvents"),
  swipeDates: () => import("@/pages/SwipeDates"),
  groups: () => import("@/pages/Groups"),
  profileScreen: () => import("@/pages/ProfileScreen"),
  myData: () => import("@/pages/MyData"),
  settings: () => import("@/pages/Settings"),
  signIn: () => import("@/pages/SignIn"),
  joinGroup: () => import("@/pages/JoinGroup"),
  friendLink: () => import("@/pages/FriendLink"),
  invitation: () => import("@/pages/Invitation"),
  privacy: () => import("@/pages/Privacy"),
  terms: () => import("@/pages/Terms"),
  support: () => import("@/pages/Support"),
  howItWorks: () => import("@/pages/HowItWorks"),
  connectIcloud: () => import("@/pages/ConnectIcloudHelp"),
  connectIcs: () => import("@/pages/ConnectIcsHelp"),
  connectGoogle: () => import("@/pages/ConnectGoogleHelp"),
  connectOutlook: () => import("@/pages/ConnectOutlookHelp"),
};
