/**
 * Danish for the errors people actually see.
 *
 * The site sends `?lang=da` or `?lang=en` with every call (src/lib/
 * supabaseFunctions.ts). Functions keep writing their errors in English, and
 * http.ts translates each one as it answers when Danish was asked for.
 * Messages meant for developers ("groupId is required") are left out on
 * purpose and pass through in English, as does anything not listed here. A
 * caller that sends no `lang` (the hourly cron, an older copy of the site)
 * gets English.
 *
 * The keys must match the English text word for word: i18n_test.ts fails if
 * one no longer appears anywhere in the functions or migrations, so a
 * reworded message can't quietly lose its translation.
 */

export type Lang = "da" | "en";

/**
 * What someone with no name is called until they choose one (a Hide My Email
 * sign-in with Apple's name removed, say). It is what `profiles` stores, so
 * it is put in the reader's language as it leaves a function (shownName).
 */
export const NO_NAME = "Someone";

/** A person's name as this reader should see it. */
export function shownName(name: string, lang: Lang): string {
  return name === NO_NAME && lang === "da" ? "Nogen" : name;
}

export function langOf(req: Request): Lang {
  return new URL(req.url).searchParams.get("lang") === "da" ? "da" : "en";
}

export const DANISH: Record<string, string> = {
  // Personal rules (#66)
  "Those rules can't be saved.": "Reglerne kunne ikke gemmes.",
  "Those periods can't be saved.": "Perioderne kunne ikke gemmes.",
  "Those times can't be saved.": "Tiderne kunne ikke gemmes.",
  "Pick a town from the list.": "Vælg en by fra listen.",
  "Pick how you get around from the list.": "Vælg fra listen, hvordan du kommer rundt.",
  "Pick a week from 5 to 12.": "Vælg en uge fra 5 til 12.",
  // Friend links (#226)
  "That friend link is not valid.": "Linket virker ikke.",
  "That friend link has expired. Ask for a new one.": "Linket er udløbet. Bed om et nyt.",
  "You have made too many friend links today. Try again tomorrow.":
    "Du har lavet for mange links i dag. Prøv igen i morgen.",
  "This is your own friend link.": "Det her er dit eget link.",
  // Sign-in and access
  "Please sign in again.": "Log ind igen.",
  "Admins only.": "Kun for administratorer.",
  "Not allowed": "Ikke tilladt",
  "Something went wrong. Please try again.": "Noget gik galt. Prøv igen.",

  // Groups and invites
  "You are not in that group.": "Du er ikke med i den gruppe.",
  "They are not in that group.": "Personen er ikke med i den gruppe.",
  "That group no longer exists.": "Gruppen findes ikke længere.",
  "Give the group a name.": "Giv gruppen et navn.",
  "Give yourself a name.": "Giv dig selv et navn.",
  "Only the person who made this group can delete it.":
    "Kun den, der lavede gruppen, kan slette den.",
  "That invite link is not valid.": "Invitationslinket er ikke gyldigt.",
  "That invite link has expired. Ask for a new one.":
    "Invitationslinket er udløbet. Bed om et nyt.",
  "That invitation is no longer open.": "Invitationen er ikke længere åben.",

  // Report and block (#142)
  "Pick a reason.": "Vælg en grund.",
  "You have sent a lot of reports today. Try again tomorrow.":
    "Du har sendt mange rapporter i dag. Prøv igen i morgen.",
  "You can't block yourself.": "Du kan ikke blokere dig selv.",
  "You can only block someone you share a group with.":
    "Du kan kun blokere nogen, du er i en gruppe med.",
  "That is not an email address.": "Det er ikke en e-mailadresse.",
  "That is too many people at once.": "Det er for mange på én gang.",
  "You have sent too many invitations today. Try again tomorrow.":
    "Du har sendt for mange invitationer i dag. Prøv igen i morgen.",
  "You have looked up too many email addresses today. Try again tomorrow.":
    "Du har slået for mange e-mailadresser op i dag. Prøv igen i morgen.",
  "This group is full (20 members).": "Gruppen er fuld (20 medlemmer).",
  "A group holds 20 people. Pick fewer.": "En gruppe kan have 20 medlemmer. Vælg færre.",
  "You have blocked someone you picked.": "Du har blokeret en af dem, du har valgt.",
  "That person isn't one of your friends.": "Personen er ikke en af dine venner.",
  "You can only share calendars with your friends.": "Du kan kun dele kalender med dine venner.",
  "That person can't be asked.": "Personen kan ikke spørges.",
  "That question is no longer open.": "Spørgsmålet er ikke åbent længere.",
  "Say yes or no.": "Svar ja eller nej.",
  "You have asked a lot of friends today. Try again tomorrow.":
    "Du har spurgt mange venner i dag. Prøv igen i morgen.",
  "You have searched for a lot of people today. Try again tomorrow.":
    "Du har søgt efter mange personer i dag. Prøv igen i morgen.",
  "You can only plan with your friends.": "Du kan kun planlægge med dine venner.",
  "Pick the friends to plan with.": "Vælg de venner, I skal planlægge med.",
  "That is a plan with friends, not a group.": "Det er en plan med venner, ikke en gruppe.",
  "You are already planning with too many sets of friends.":
    "Du planlægger allerede med for mange forskellige venner.",
  "You are already in 20 groups, which is the limit.":
    "Du er allerede med i 20 grupper, som er grænsen.",

  // Suggested events
  "That event no longer exists.": "Aftalen findes ikke længere.",
  "Only people in the group can search this vote again.":
    "Kun dem i gruppen kan søge efter nye datoer til afstemningen.",
  "Only an open vote can be searched again.": "Kun en åben afstemning kan få nye datoer.",
  "Everyone added must be in the group.": "Alle, der bliver tilføjet, skal være med i gruppen.",
  "Give the event a name.": "Giv aftalen et navn.",
  "Choose 1 to 7 days to answer in.": "Vælg mellem 1 og 7 dage at svare i.",
  "The place and note must be text.": "Sted og note skal være tekst.",
  "Only the person who suggested this event can change it.":
    "Kun den, der foreslog aftalen, kan ændre den.",
  "That event has been cancelled.": "Aftalen er aflyst.",
  "Everyone invited must be in the group.": "Alle inviterede skal være med i gruppen.",
  "You can't leave yourself out of your own event.":
    "Du kan ikke lade dig selv være ude af din egen aftale.",
  "Those event settings aren't valid.": "Aftalens indstillinger er ikke gyldige.",
  "You weren't asked about that event.": "Du blev ikke spurgt om den aftale.",
  "That question is no longer asked.": "Det spørgsmål bliver ikke stillet længere.",
  "That event is no longer waiting for answers.": "Aftalen venter ikke længere på svar.",
  "It's too late to answer this one.": "Det er for sent at svare på den her.",
  "That date has already begun.": "Den dato er allerede begyndt.",
  "Those dates aren't valid any more. Search again.": "Datoerne er ikke gyldige længere. Søg igen.",
  "Only the person who suggested this event can choose its date.":
    "Kun den, der foreslog aftalen, kan vælge datoen.",
  "That shortcut isn't valid.": "Genvejen er ikke gyldig.",
  "That picture can't be used. Try another one.": "Det billede kan ikke bruges. Prøv et andet.",
  "That shortcut no longer exists.": "Genvejen findes ikke længere.",
  "You can keep at most 12 shortcuts. Delete one first.":
    "Du kan højst have 12 genveje. Slet en først.",
  "Only the person who suggested this event can send a reminder.":
    "Kun den, der foreslog aftalen, kan sende en påmindelse.",
  "You have already sent a reminder today.": "Du har allerede sendt en påmindelse i dag.",
  "Only the person who suggested this event can change its deadline.":
    "Kun den, der foreslog aftalen, kan ændre svarfristen.",
  "Only the person who suggested this event can cancel it.":
    "Kun den, der foreslog aftalen, kan aflyse den.",
  "You suggested this event, so cancel it instead.": "Du foreslog aftalen, så aflys den i stedet.",
  "That event is no longer going ahead.": "Aftalen bliver ikke til noget længere.",
  "This group already has 20 events waiting for answers.":
    "Gruppen har allerede 20 aftaler, der venter på svar.",
  "Only upcoming events everyone has accepted can be added.":
    "Kun kommende aftaler, som alle har sagt ja til, kan tilføjes.",

  // Accounts and admin
  "That account no longer exists.": "Kontoen findes ikke længere.",
  "That account isn't connected.": "Den konto er ikke forbundet.",
  "You can't delete your own account from admin mode.":
    "Du kan ikke slette din egen konto fra admin-tilstand.",

  // Calendars
  "Connection not found": "Forbindelsen blev ikke fundet",
  "Invalid event priority": "Ugyldig prioritet",
  "Cannot identify a single calendar event":
    "Vi kan ikke skelne aftalen fra andre aftaler, eller kalenderen mangler at synkronisere.",
  "Calendar not found": "Kalenderen blev ikke fundet",
  "Keep the name to 60 characters.": "Navnet må højst være 60 tegn.",
  "Keep the category's name to 30 characters.": "Kategoriens navn må højst være 30 tegn.",
  "We can't add events to that calendar.": "Vi kan ikke lægge aftaler i den kalender.",
  "Choose a primary calendar first.": "Vælg en primær kalender først.",

  // Planning with AI
  "Describe the event in a few words.": "Beskriv aftalen med et par ord.",
  "The AI needs your yes first.": "AI'en skal have dit ja først.",
  "That has a word we don't allow. Try another.":
    "Det indeholder et ord, vi ikke tillader. Prøv et andet.",
  "You've used all your AI planning for today. Plan it by hand, or try tomorrow.":
    "Du har brugt al din AI-planlægning for i dag. Planlæg selv, eller prøv i morgen.",
  "AI planning is used up for today. Plan it by hand, or try tomorrow.":
    "AI-planlægningen er brugt op for i dag. Planlæg selv, eller prøv i morgen.",
  "AI planning isn't available right now. Plan it by hand, or try again.":
    "AI-planlægningen virker ikke lige nu. Planlæg selv, eller prøv igen.",
  "We couldn't make an event of that. Try saying it another way.":
    "Vi kunne ikke få en aftale ud af det. Prøv at sige det på en anden måde.",

  // Tell Casy: entries in your own calendar
  "Say when you're away or busy in a few words.":
    "Sig med et par ord, hvornår du er væk eller optaget.",
  "You've told us as much as you can today. Try again tomorrow.":
    "Du har fortalt os så meget, du kan i dag. Prøv igen i morgen.",
  "We couldn't read that right now. Try again.": "Vi kunne ikke læse det lige nu. Prøv igen.",
  "We couldn't make a calendar entry of that. Try saying it another way.":
    "Vi kunne ikke få en kalenderpost ud af det. Prøv at sige det på en anden måde.",
  "Say what you want for your time in a few words.":
    "Sig med et par ord, hvad du ønsker for din tid.",
  "We couldn't make a rule of that. Try saying it another way.":
    "Vi kunne ikke få en regel ud af det. Prøv at sige det på en anden måde.",
  "Say why in a few words.": "Sig med et par ord hvorfor.",
  "We couldn't make anything of that. Try saying it another way.":
    "Vi kunne ikke få noget ud af det. Prøv at sige det på en anden måde.",
  "Pick a reason, or write a short one.": "Vælg en grund, eller skriv en kort.",
  "You can only say why once you've said no to a date.":
    "Du kan først sige hvorfor, når du har sagt nej til en dato.",
  "Those entries aren't valid.": "Posterne er ikke gyldige.",
  "That entry doesn't exist.": "Posten findes ikke.",
  "You can keep at most 100 entries. Delete some first.":
    "Du kan højst have 100 poster. Slet nogle først.",

  // Event labels, corrected by hand
  "Write what is wrong with the label.": "Skriv, hvad der er forkert.",
  "You've corrected labels as many times as you can today. Try again tomorrow.":
    "Du har rettet så mange vurderinger, som du kan i dag. Prøv igen i morgen.",
  "AI is used up for today. Try again tomorrow.": "AI er brugt op for i dag. Prøv igen i morgen.",
  "We couldn't label it again right now. Try again.":
    "Vi kunne ikke vurdere den igen lige nu. Prøv igen.",
  "We couldn't label it again this time. Try saying it another way.":
    "Vi kunne ikke vurdere den igen denne gang. Prøv at sige det på en anden måde.",

  // iCloud
  "Enter your Apple account email and your app-specific password.":
    "Skriv e-mailen til din Apple-konto og din app-specifikke adgangskode.",
  "Apple rejected that email or password. Use an app-specific password (not your Apple ID password) with the Apple ID email it belongs to.":
    "Apple afviste den e-mail eller adgangskode. Brug en app-specifik adgangskode (ikke din Apple-id-adgangskode) sammen med det Apple-id, den hører til.",
  "That Apple account has no calendars we can read.":
    "Den Apple-konto har ingen kalendere, vi kan læse.",
  "Couldn't reach Apple Calendar (network error or timeout).":
    "Kunne ikke nå Apple-kalenderen (netværksfejl eller timeout).",
  "Apple Calendar redirected too many times.": "Apple-kalenderen viderestillede for mange gange.",
  "Apple Calendar sent back more data than we accept.":
    "Apple-kalenderen sendte flere data, end vi tager imod.",
  "Apple Calendar sent a response we couldn't read.":
    "Apple-kalenderen sendte et svar, vi ikke kunne læse.",
  "Couldn't find your Apple calendar account.": "Kunne ikke finde din Apple-kalenderkonto.",
  "Couldn't find your Apple calendars.": "Kunne ikke finde dine Apple-kalendere.",
  "Apple returned an address we couldn't read.": "Apple sendte en adresse, vi ikke kunne læse.",
  "Apple pointed us at an unexpected server, so we stopped.":
    "Apple sendte os til en uventet server, så vi stoppede.",
  "Apple didn't let us add events to that calendar.":
    "Apple lod os ikke lægge aftaler i den kalender.",
  "Apple didn't let us remove the event.": "Apple lod os ikke fjerne aftalen.",
  "That calendar is no longer in the Apple account.":
    "Den kalender findes ikke længere på Apple-kontoen.",
  "Reconnect your Apple account under Connected calendars.":
    "Forbind din Apple-konto igen under Forbundne kalendere.",
  "Couldn't reach Apple Calendar. We'll try again within the hour.":
    "Kunne ikke nå Apple-kalenderen. Vi prøver igen inden for en time.",

  // Calendar links
  "That doesn't look like a valid link.": "Det ligner ikke et gyldigt link.",
  "That link doesn't look like a calendar feed (no VCALENDAR found).":
    "Det link ligner ikke en kalender (der er ingen VCALENDAR).",
  "Couldn't read that calendar feed. Is it a valid .ics link?":
    "Kunne ikke læse kalenderen. Er det et gyldigt .ics-link?",
  "That feed has too many events to import.":
    "Kalenderen har for mange aftaler til at blive hentet.",
  "Only https:// (or webcal://) links are supported.": "Kun https://- og webcal://-links virker.",
  "Links with a username or password in them aren't supported.":
    "Links med et brugernavn eller en adgangskode i virker ikke.",
  "Links on non-standard ports aren't supported.":
    "Links på andre porte end standarden virker ikke.",
  "That link points at a private or internal address.":
    "Linket peger på en privat eller intern adresse.",
  "Couldn't reach that link (network error or timeout).":
    "Kunne ikke nå linket (netværksfejl eller timeout).",
  "That link redirects too many times.": "Linket viderestiller for mange gange.",
  "That feed is larger than 5 MB.": "Kalenderen fylder mere end 5 MB.",
};

/** Messages with a number or name in them, matched by shape. */
export const DANISH_PATTERNS: [RegExp, (...groups: string[]) => string][] = [
  [/^That link responded with HTTP (\d+)\.$/, (status) => `Linket svarede med HTTP ${status}.`],
  [
    /^Apple Calendar responded with HTTP (\d+)\.$/,
    (status) => `Apple-kalenderen svarede med HTTP ${status}.`,
  ],
  [
    /^This feed uses the time zone "(.+)" without defining it, so event times can't be placed reliably\.$/,
    (zone) =>
      `Kalenderen bruger tidszonen "${zone}" uden at definere den, så tidspunkterne kan ikke placeres sikkert.`,
  ],
];

export function translateError(message: string, lang: Lang): string {
  if (lang === "en") return message;
  const exact = DANISH[message];
  if (exact) return exact;
  for (const [pattern, render] of DANISH_PATTERNS) {
    const match = message.match(pattern);
    if (match) return render(...match.slice(1));
  }
  return message;
}
