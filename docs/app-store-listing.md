# App Store listing (#146, #271, #202)

The texts for the App Store page, in both languages, ready to paste into App
Store Connect. From 1.1.0 the app is "Vi finder lige en dag" in Danish and "We'll find a day"
in English (#267, #271): it speaks as "vi" / "we", and "Casy" stays only as
the company, the domain and code names. Apple asks for a name unique on the
whole store per language: if "We'll find a day" is taken, try "We'll find a
day: group dates".
Danish is the primary localization, English the second (U.S. and U.K. the
same texts). No emojis and no long dashes. Limits are Apple's: name 30,
subtitle 30, promotional text 170, keywords 100 (comma separated, no spaces
after the commas), description 4000.

Written to be true to what 2.0.0 does (the data paragraph follows the calendar
permission text and the privacy policy: change all three together). Google and
Outlook calendars are not mentioned: in the app they come in through the
phone's own calendars.

## Basics

| Field | Value |
|---|---|
| Bundle id | app.casy |
| Devices | iPhone only (`TARGETED_DEVICE_FAMILY = 1`, #147), so no iPad screenshots |
| Version | 2.0.0, the same as the build |
| Release | **Manually release this version**, so Apple's approval doesn't set the day. Choose the **phased release** as well: this is an update |
| Primary category | Productivity |
| Secondary category | Lifestyle |
| Price | Free |
| Copyright | 2026 Asbjørn Morris Bay |
| Support URL | https://casy.app/support (Hjælp og kontakt, public, both languages) |
| Marketing URL | https://casy.app |
| Privacy policy URL | https://casy.app/privacy |
| Age rating | 4+, as Apple worked it out from the questionnaire on 2026-11-04 (answered truthfully: user generated content yes, no messaging or chat, no advertising, violence, mature or gambling content, web browsing or purchases; no override). Answer it again the same way if the app changes what people can share. |

## Being found in App Store search (#256)

Apple ranks a new app with few downloads or ratings low, and the name is the
strongest field, then the subtitle, then the hidden keywords. So:

1. **The name** is the whole phrase people already say, "Vi finder lige en
   dag" in Danish and "We'll find a day" in English: searching the phrase
   finds it.
2. **Keywords** hold no word that is already in the name (Apple counts each
   once) and keep **casy** for a few months, so people searching the old name
   still find it.
3. **Danish is primary**, with an English (U.K.) page as well as English
   (U.S.), so the Danish App Store searches both languages.
4. **Ratings**: the app asks for one after a date is agreed (`lib/appReview.ts`).
5. **Optional, costs money**: Apple Ads on "vi finder lige en dag" and "casy"
   in Denmark.

The name, subtitle and keywords only change with a new version.

### In App Store Connect, step by step (2.0.0)

1. https://appstoreconnect.apple.com/apps, the app, then "+" next to iOS App
   for version **2.0.0**. The name and subtitle stay as they are.
2. In the 2.0.0 version page, for each of Danish, English (U.K.) and English
   (U.S.) (switch at the top right): the screenshots, the promotional text, the
   description, the keywords and What's New below. Screenshots: the six in
   "Casy App Store screenshots light/2.0.0 Dansk" (Danish) and "2.0.0 English"
   (both English pages), under the 6.3 inch iPhone; take the old ones out.
3. **Build**: the 2.0.0 build from `npm run release:ios` on `main`.
4. **App Review Information**: the notes below, and Alex's password after
   `npm run review-demo`.
5. **Version Release**: "Manually release this version", and the phased release.
6. **Add for Review**, then **Submit**. When Apple has approved it, it waits
   for "Release This Version".

Blind date (#311) is not in the texts below: it is off for everyone until 2.0 is
out and people have updated, then on for every group (`BLIND_DATE_GROUPS`); add a
line once it is `all`.

## Danish (primary)

**Name** (21/30): Vi finder lige en dag

**Subtitle** (25/30): Find dagen, hvor alle kan

**Promotional text** (140/170):
Læg alles kalendere oven på hinanden, og se grønt, når alle kan. Vi foreslår de bedste datoer, I swiper ja eller nej, og så er dagen fundet.

**Keywords** (99/100):
casy,kalender,planlægning,gruppe,venner,aftale,møde,fælles,ledig,invitation,afstemning,dato,weekend

**Description** (2087/4000):

"Vi finder lige en dag." Det siger alle i gruppechatten, og så sker der ikke mere. Nu gør der. Appen lægger jeres kalendere oven på hinanden og viser de dage, hvor alle kan.

Sådan virker det
1. Søg efter dine venner på navn, og saml dem i en gruppe. Er de ikke i appen endnu, så send et link: det fører til appen og ind i gruppen.
2. Alle lader os se, hvornår de er optaget, i de kalendere, der allerede ligger på telefonen.
3. Du vælger, hvad I skal: en aften, en fast aftale eller en hel ferie. Vi finder de bedste datoer.
4. Datoerne sendes til gruppen, og vennerne swiper ja eller nej.
5. Når dagen er fundet, kan den lægges i alles kalender.

Se det med det samme
- Læg dine venners kalendere oven på din egen måned. Dagen bliver grøn, når alle kan.
- Kan alle aldrig på samme tid? Du bestemmer, hvor mange der må mangle, og hvem der skal med.
- Planlæg med en enkelt ven eller flere, uden at lave en gruppe.

Dine regler
- Sig det med dine egne ord: aldrig før kl. 10 i weekenden, højst to aftaler om ugen, ikke i skoleferien.
- Vi finder kun datoer, der passer med dine regler. Dine venner ser aldrig reglerne, kun at du ikke kan.

Det kan appen også
- Faste aftaler, for eksempel den første fredag i måneden.
- Afstemning med et swipe: ja til højre, nej til venstre, og op for "helst ikke".
- Et enkelt tryk påminder dem, der mangler at stemme.
- Planlæg med AI: skriv eller sig, hvad I vil, og vi sætter det op for dig.
- AI, der sorterer dine kalendere, finder dine rejser og gætter på, om en heldagsaftale lader dig have aftenen fri. Det er valgfrit: AI'en gør intet, før du siger ja.
- Besked, når du skal stemme, og når dagen er fundet. Du vælger selv, hvad du får besked om.

Dine data
Fra dine kalendere får vi kun at vide, hvornår du er optaget, ikke hvad dine aftaler hedder. Navnene bliver på din telefon, medmindre du selv siger ja til vores AI. Folk kan finde dig på dit navn, men kun dine venner ser, hvornår du er optaget. Der er ingen reklamer og ingen sporing. Du kan se alt, vi har om dig, hente en kopi og slette din konto i appen.

Lavet i Danmark, og gratis.

**What's New** (451/4000):

Hele appen er bygget forfra til iPhone, og den kan meget mere.

- Grønt, når alle kan: læg dine venners kalendere oven på din egen måned.
- Dine regler: sig det med dine egne ord, og vi finder kun dage, der passer.
- Venner: søg efter dem på navn, og føj dem til dine grupper med det samme.
- Faste aftaler: hver uge, hver måned, eller som I vil have det.
- Heldagsaftaler: med AI slået til gætter vi på, om du har aftenen fri. Du kan altid rette det.

## English (U.S. and U.K.)

**Name** (16/30): We'll find a day

**Subtitle** (25/30): Find the day everyone can

**Promotional text** (152/170):
Lay everyone's calendars on top of each other and see green when everyone can. We suggest the best dates, you all swipe yes or no, and the day is found.

**Keywords** (94/100):
casy,calendar,schedule,group,friends,availability,meeting,poll,plan,invite,shared,weekend,date

**Description** (2128/4000):

"We'll find a day." Everyone says it in the group chat, and then nothing happens. Now it does. The app lays your calendars on top of each other and shows the days everyone can make.

How it works
1. Search for your friends by name and gather them in a group. If they aren't in the app yet, send a link: it leads to the app and into the group.
2. Everyone lets us see when they are busy, in the calendars already on their phone.
3. You choose what you are planning: an evening, a recurring event or a whole holiday. We find the best dates.
4. The dates go to the group, and your friends swipe yes or no.
5. Once the day is found, it can go into everyone's calendar.

See it at once
- Lay your friends' calendars on top of your own month. A day turns green when everyone can.
- Never a time that suits all of you? You decide how many may be missing, and who must be there.
- Plan with one friend or several, without making a group.

Your rules
- Say it in your own words: never before 10 on weekends, no more than two events a week, not in the school holidays.
- We only find dates that fit your rules. Your friends never see the rules, only that you can't make it.

The app can also
- Plan recurring events, such as the first Friday of the month.
- Let the group vote with a swipe: yes to the right, no to the left, and up for "rather not".
- Remind the ones who haven't voted yet, with one tap.
- Plan with AI: write or say what you want, and we set it up for you.
- Use AI to sort your calendars, find your trips and guess whether an all-day event leaves your evening free. It is optional: the AI does nothing until you say yes.
- Tell you when it is your turn to vote and when the day is found. You choose what you hear about.

Your data
From your calendars we only learn when you are busy, not what your events are called. The names stay on your phone unless you yourself say yes to our AI. People can find you by your name, but only your friends see when you are busy. There are no ads and no tracking. You can see everything we have about you, download a copy and delete your account in the app.

Made in Denmark, and free.

**What's New** (475/4000):

The whole app is rebuilt from scratch for iPhone, and it can do much more.

- Green when everyone can: lay your friends' calendars on top of your own month.
- Your rules: say it in your own words, and we only find days that fit.
- Friends: search for them by name and add them to your groups right away.
- Recurring events: every week, every month, or however you want it.
- All-day events: with AI turned on, we guess whether your evening is free. You can always correct it.

## What's New, earlier versions

- 1.0: "Casys første version." / "The first version of Casy."
- 1.0.1 to 1.0.3: fixes; 1.0.3 was never released (its changes are in 1.1.0).
- 1.1.0: the new name, reminders for those who haven't voted, and one link all the way into the group.

## Screenshots

App Store Connect requires "iPhone with Dynamic Island (medium display)",
1206 x 2622 (6.3 inch); 6.9 inch is optional and left out. Six slides on the
app's orange with its bubbles, in the listing's language. They are seen small,
between other apps, so each has one idea, a line of a few words and one thing to
look at, lifted out of the screen; a whole busy screen shrunk to a phone said
nothing (23 Dec 2026). The first four tell of the same Friday:

1. The day, side by side, and the time they all have: "Find dagen, hvor alle kan" / "Find the day everyone can"
2. The month: "Grønt betyder, at alle kan" / "Green means everyone can"
3. The card on its way to a yes, without its KAN stamp, which would lie over the date: "Swipe ja, hvis du kan" / "Swipe yes if you can"
4. The date in its day, the calendar at rest and the confetti only around the line: "Så er dagen fundet" / "And the day is found"
5. Your rules: "Aldrig før 10? Bare sig det" / "Never before 10? Just say so"
6. Only the name, "VI FINDER / LIGE EN DAG"

`npm run appstore:shots` makes them (`scripts/native/appstore-shots.sh`): the
iPhone app's own screens on an iPhone 17 simulator made for it, over made-up
friends with calm calendars (`scripts/native/store-world.ts`, never real
people), taken by `AppStoreUITests`, then set in a drawn iPhone by
`e2e/appstore.spec.ts`. They land in "Casy App Store screenshots light/2.0.0
Dansk" and "2.0.0 English", the folder beside the code that git leaves out.
`-- --slides` makes only the slides again, for a changed line, and `-- testVote`
one picture and the slides.

## App Store Connect forms (#142)

Answers taken from the code. App Privacy must say the same as
`ios/App/App/PrivacyInfo.xcprivacy` and the privacy policy's "What Casy
stores": change all three together.

### App Privacy

- Tracking: **No.** Casy has no ads, no analytics and no third-party SDKs that
  track.
- Data collected: **Yes.** Every type below is **linked to the user**, **not
  used for tracking**, and used for **App Functionality** only:

| App Store Connect type | What it is in Casy |
|---|---|
| Contact Info > Name | The display name (or the name Sign in with Apple sends the first time), which anyone with an account can search for (#334) unless it is turned off in Settings |
| Contact Info > Email Address | The sign-in address |
| Identifiers > User ID | The account id |
| Identifiers > Device ID | The phone's random id for its calendar connection, and the push token |
| User Content > Photos or Videos | Profile, group and genvej pictures, if chosen |
| User Content > Other User Content | Group and event names, places, notes, rules and periods (with the town a rule asks for, picked from a list), a blind date's answer until it is settled, text for the AI |
| Other Data > Other Data Types | Busy times: start and end only, never titles |
| Usage Data > Product Interaction | Each AI call noted (when, which feature, for whom, never text), 30 days, for the daily limit |

- Not collected: location (the phone's place is never read; a rule's town is picked by hand, see above), contacts (the contact picker's choices never leave
  the phone), audio (Apple's speech recognition gives Casy only text), health,
  financial info, browsing or search history (a search for a person is only counted, for the daily limit), purchases, diagnostics (no crash
  reporting), sensitive info. Feedback is an email the person sends from their
  own mail app, not data the app collects.
- Product Interaction was declared on 2026-11-04: the AI call notes are close
  enough to Apple's "how the user interacts with the app" that leaving it out
  risked being told it was missing. The privacy policy already describes them.

### Export compliance

`ITSAppUsesNonExemptEncryption` is `false` in `Info.plist`, so App Store Connect
does not ask for each build. If asked anyway: the app uses only the encryption
built into iOS (HTTPS, the Keychain) and SHA-256 hashing (Sign in with Apple's
nonce), which is exempt; no encryption of its own.

### Age rating

4+, with no override (see Basics above). Apple's ratings are 4+, 9+, 13+, 16+ and
18+ since 2025; the answers, not a target number, decide it.

## Notes for App Review

Paste into the review notes field (at most 4000 characters, these are 3138):

> We'll find a day (Danish: Vi finder lige en dag) helps groups of friends
> find a date everyone can make. Version 2.0.0 is the same service with the
> same accounts; the whole app is rebuilt natively in Swift and no longer
> contains a web view. Sign in with the demo account below (email and
> password, no email code is needed). The demo account, Alex, already has a
> calendar with sample events and is in the group "Friday dinners" with two
> other demo accounts, Sara and Jonas, so every screen can be tried. The app
> follows the phone's language; the Danish names are in brackets. On the home
> page: the faces at the top lay the group's calendars on the month, green
> when everyone can; "Plan" (Planlæg) finds dates for the group; the round
> button beside it, "Events" (Aftaler), has Sara's vote "Dinner at Sara's"
> waiting for your answer and the agreed "Sunday brunch"; "Profile" (Profil)
> has groups, friends and "Your rules" (Dine regler). On first opening, a
> sheet says that friends find each other by name and shows Alex's; the next
> says why the app wants the calendar, and "Continue" (Fortsæt) leads to
> iOS's own question; the app works whichever answer is given. The review
> device may have no events, which is why Alex's calendar is a connected
> calendar link with sample events. Invites: someone without the app who taps
> an invite link is sent to the App Store, and the link is copied as they go;
> the app reads the copied link only when they tap a button to use it. The
> app's AI is Claude from Anthropic, a third party, and is optional. Nothing
> is sent to it until the person says yes on the sheet "Turn on AI?" (Slå AI
> til?), which says what is sent and to whom. It appears on the home page and
> when an AI button is pressed; "Not now" leaves the app fully usable, and the
> yes can be withdrawn under Profile, Your data. Background modes: the app
> reads the phone's calendars with EventKit in the background, and a silent
> notification asks it to do so when somebody in the group is planning, or
> before the app itself looks for a day for them, so the dates found are up to
> date; without a yes to the AI only busy times are sent. "Blind date" is a
> new feature, switched on from our server for everyone some time after this
> release, so it isn't shown yet: the app asks a group whether they want to meet
> on a day most of them can, everyone answers in secret, and only when at
> least two have said yes are those told. It is about friends in a group they
> already share, never strangers, and is not a dating feature; each person can
> switch it off on the group's page. People find each other by name under
> Profile, Friends, and ask to be friends; only after a yes does each see when
> the other is busy, and either can stop at any time. A friend can add you to a
> group; anyone else has to ask first. Words that break the terms
> are refused when text is saved, and a report alerts the developer by email.
> Reporting and blocking are under "Report or block" (Rapportér
> eller bloker) in a group and in a friend request, and "Report" (Rapportér) on an event. Deleting the account is
> under Profile and works on the demo account too. Contact:
> asbjornbay@gmail.com

### The demo accounts

`npm run review-demo` builds them (`supabase/review/`), the same way every
time; run it before each submission, since a reviewer may vote, leave the group
or delete the account. It deletes the earlier demo accounts first (through the
app's own account deletion), then makes Alex, Sara and Jonas with the sample
calendars in `public/review/`, makes them friends, then the group, Sara's vote (three Fridays at least
a week away, no deadline, Sara and Jonas have answered) and the agreed brunch.
Alex has not said yes to the AI, so the reviewer sees the question. Run from the repo root, in your own terminal:

```bash
read -rsp "Alex's password: " REVIEW_PASSWORD && echo && export REVIEW_PASSWORD && npm run review-demo -- you@gmail.com
```

- The emails are plus-aliases of the address given (`you+casy-review@gmail.com`
  is Alex, the account the reviewer uses; `+casy-sara`, `+casy-jonas`), so any
  email Casy sends them reaches you and none bounces.
- `REVIEW_PASSWORD` is Alex's password: 12 or more characters with letters and
  digits, typed at the prompt, never saved. The same one goes in App Store
  Connect's sign-in information; use the same each run so it stays right there.
  Sara's and Jonas's are random and thrown away.
- It needs the service role key in `.env.local` and the feeds live on casy.app
  (they ship with `main`).
- Admin mode's counts include the three demo accounts.
- Check that sign-in works from a fresh install on the review device (Casy has
  no CAPTCHA, #203; a password sign-in counts towards no email limit).
