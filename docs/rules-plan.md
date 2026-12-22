# Rules that cover everything: the plan

Written 2026-12-20, before any of it was built; steps 1 (#292), 2 (#293), 3 (#294, #301), 4 (#295), 5 (#296), 6 (#297) and the school holidays of 7 (#298) are now, and of 8 "I can, whatever my calendar says" (E9), "Set the plan up" (E8), "Nudge me" (E6) and "Answer for me" (E7, #299). It follows Dine regler (#66), which has eight fixed kinds of rule. Read this before starting a step, and change it here first when a decision changes. All names are made up.

## The idea

Today a rule is one of eight ready-made kinds, so anything nobody thought of can't be said. Adding a hundred more kinds would not fix that. Instead, a rule is put together from small **tests**, each a question with the answer yes or no:

> **what happens** + **when all of these are true** (or all of those) + **except when**

> "I don't want to meet the football group if Anders isn't coming, if it's a Friday in April before five, and it's sunny."
>
> Never, when: group is Fodbold **and** Anders isn't coming **and** it's a Friday **and** it's April **and** it's before 17:00 **and** it's sunny.

That is six tests, and none of them was made for that sentence. The list below has 76 tests that combine freely, and that is where the "ridiculous amounts" come from. The AI does the combining; the person only talks.

Three things make it hold together:

1. **Three answers, not two.** A test says yes, no or **don't know yet**. Nobody knows the weather in April in December, so the sunny part says "don't know yet". The date stays open, and the rule is checked again when the forecast arrives.
2. **A ladder, so nothing is impossible.** Each test is answered by the first of these that can:
   1. worked out by our own code (day, time, group, who is free)
   2. worked out on the phone, which sends only the resulting times (what is in your own calendar)
   3. read by the AI from the event (is it a dinner, does it cost money)
   4. looked up in the world (weather, a home match)
   5. told once by the person ("I have the children this week")
   6. asked when the time comes ("Can your sister babysit?")

   The last two are why we can say it covers everything: what no computer can know, the person answers with one tap.
3. **The rule is shown as one plain sentence, with real dates.** The sentence is made by our code from the rule itself, never by the AI, so what it says is what will happen. Under it: "This takes away Fri 9 April and Fri 16 April."

## What a test of the idea showed

A throwaway version (the tests, the AI's instructions and the engine) was built and measured before writing this. The AI was Claude Haiku 5.5, the one the app uses.

| What was tried | Result |
| --- | --- |
| The Anders, April and sunshine sentence | right every time, with "don't know yet" when there is no forecast |
| Written situations the instructions had never seen, first batch | 140 of 156 right |
| Second unseen batch, after fixing what the first showed | 101 of 111 (3 of the 10 misses were a mistake in the test version's weekend) |
| Unseen sentences with "except" | 81 of 81 |
| 144 unseen sentences from 24 invented people | 140 became rules; in 111 of those nothing was left out |
| 40 of those read by hand | 32 right, 5 missed a part and said so, 1 missed a part silently, 2 would do the wrong thing |
| 10 people with 30 rules each, 13 months | 82 ms typically, 104 ms at worst |
| Price | about a tenth of a cent per sentence |

What to take from it:

- **The idea works, and the AI is still wrong sometimes:** 3 to 10 in a hundred. That can't be trained away, so the plain sentence and the dates are part of step 1, not a nicety.
- **Most rules are short.** 253 of 529 rules had one test, 185 had two, 67 had three and 24 had four or more.
- **The sentences were made up by an AI playing people**, not collected from users. Read the "needed" numbers below as a guide to the order, not as truth.

## What a rule can do

"Needed" is how many of the 280 sentences used it. Difficulty: **easy** = the server already knows it; **medium** = known somewhere, but it has to be carried across or matched; **hard** = needs a new source, or acts for the person.

| # | Effect | Someone says | How | Needed | Difficulty | Step |
| --- | --- | --- | --- | --- | --- | --- |
| E1 | Never | "Never on Mondays" | busy time of your own, as today | 238 | easy | 1 |
| E2 | Rather not | "I'd rather not after ten" | the `skip` time we have today | 42 | easy | 1 |
| E3 | Prefer | "Saturdays suit me best" | extra points in the server's ranking, so nobody sees whose wish it was | 99 | medium | 1 |
| E4 | Ask me first | "Ask me before anything past nine" | the date stays open and you get a question | 12 | medium | 5 |
| E5 | Tell me, privately | "Let me know if it's the night before an exam" | a push and a note only you see | 9 | medium | 5 |
| E6 | Nudge me | "If we haven't met for a month, find a date" | a daily check that makes a suggestion ready; you press send | 8 | hard | 8 |
| E7 | Answer for me | "Always say yes to my sister" | has your yes ready for the vote, sent when you press Send | 6 | hard | 8 |
| E8 | Set the plan up | "When I plan football it's always two hours at the pitch" | fills in Planlæg before you start | 4 | medium | 8 |
| E9 | I can, whatever my calendar says | "Ignore the gym if it's the old gang" | cuts your calendar blocks, as Tider du kan does | 1 | medium | 8 |
| E10 | Part of it | "I can come, but I have to leave at ten" | the date stays possible, with a note the group sees | not tested | hard | later |
| E11 | One rule beats another | "Family goes before everything" | an order between rules when they disagree | not tested | medium | later |

## Every test

Marked * = thought of since, and not in the tested version. The rest were tested.

### When it is

All of it is arithmetic on a date, so every one is certain, private and free. This is also what people say most: 167 of 280 sentences name a weekday and 122 a time of day.

| # | Test | Someone says | How | Difficulty | Step |
| --- | --- | --- | --- | --- | --- |
| W1 | Weekday | "not on Sundays", "weeknights only" | date | easy | 1 |
| W2 | Time of day | "before five", "done by eleven" | date | easy | 1 |
| W3 | Month or season | "in April", "all summer" | date | easy | 1 |
| W4 | Between two dates | "until my exam on 14 January" | date | easy | 1 |
| W5 | Same date every year | "never on 12 March", "between Christmas and New Year" | date | easy | 1 |
| W6 | First, second or last weekday of the month | "the last Friday of the month" | date | easy | 1 |
| W7 | Day of the month | "the week before payday", "the last three days" | counted from either end | easy | 1 |
| W8 | Odd or even weeks | "I have the children in even weeks" | ISO week number | easy | 1 |
| W9 | Every second, third or Nth week | "every third weekend I'm on duty, next time on the 9th" | counted from the date named | easy | 1 |
| W10 | Public holiday, or the day before or after | "not the night before a holiday" | Danish holidays are already computed | easy | 1 |
| W11 | Squeezed-in day * | "the Friday after Ascension Day" | a working day between a holiday and a weekend | easy | 1 |
| W12 | Short notice | "not with less than two days' warning" | from today | easy | 1 |
| W13 | Far ahead * | "I can't promise anything two months out" | from today | easy | 1 |
| W14 | Dark or light | "home before dark", "only while it's light" | sunset is already computed for Copenhagen | easy | 1 |
| W15 | School holidays (built, #298) | "not in the autumn break" | worked out from the pattern nearly all municipalities follow; you pick the week of the winter one (7 or 8 nearly everywhere) | medium | 7 |

### Who is there

Nothing here is new to us: groups, members and who is free are known when dates are searched. What is hard is deciding what "is coming" means before anyone has answered (see the hard parts).

| # | Test | Someone says | How | Needed | Difficulty | Step |
| --- | --- | --- | --- | --- | --- | --- |
| P1 | Which group | "not with my colleagues at weekends" | the name is matched to your groups by us | 65 | easy | 1 |
| P2 | Someone is a member | "groups Mikkel is in" | members | 2 | easy | 1 |
| P3 | Size of the group | "big groups only on Saturdays" | members | 3 | easy | 1 |
| P4 | Someone is coming, or isn't | "only if Anders is there" | free in the search; their answer after the vote | 58 | medium | 2 |
| P5 | One of several, or all of them | "if Sofie or Ida can" | as P4 | in P4 | medium | 2 |
| P6 | At least two of these * | "if two of my close friends are in" | as P4, counted | not tested | medium | 2 |
| P7 | How many are coming | "not if it's only three of us" | as P4, counted | 5 | medium | 2 |
| P8 | Only the two of us * | "never just me and Jonas" | P4 and P7 together, as a private heads-up (E5), never a block | not tested | medium | 5 |
| P9 | Who suggested it | "if Mette asks, I'm in" | the person planning, then the event's owner | 3 | easy | 4 |
| P10 | Someone new to me * | "not if I don't know anyone" | no shared event or friendship before | not tested | medium | 3 |
| P11 | Partners or children welcome | "only if the children can come" | the AI reads the event (V8) | in V8 | medium | 4 |

### Your own time

The server knows your busy times and what your calendars are for (work, school). **What an event is** (a night shift, an exam) is known only by your phone, and that stays so: the phone answers the test itself and sends only the times it gives.

| # | Test | Someone says | How | Difficulty | Step |
| --- | --- | --- | --- | --- | --- |
| M1 | Work or school that day | "not on days I work" | the calendar's purpose | easy | 3 |
| M2 | Day off | "only when I'm off" | no work or school. Not the same as an empty calendar | easy | 3 |
| M3 | Nothing at all that day | "only on completely empty days" | busy times | easy | 3 |
| M4 | Early start the next day | "not late if I start before nine" | busy times and purpose, as today | easy | 3 |
| M5 | Late the night before | "not the day after a late night" | as today | easy | 3 |
| M6 | Minutes before or after something | "an hour's air after work" | as today's buffer, for any kind of event | easy | 3 |
| M7 | Enough sleep * | "nine hours between coming home and getting up" | M6 from the evening to the next start | easy | 3 |
| M8 | Another plan the same day or weekend | "one thing a weekend" | agreed plans | easy | 3 |
| M9 | Away or on holiday | "not the day I come home" | away entries; trips you said yes to are on the phone | easy | 3 |
| M10 | After a night shift | "nothing the day after a night shift" | labels on the phone | medium | 3 |
| M11 | Near an exam or a deadline | "nothing three days before an exam" | labels on the phone | medium | 3 |
| M12 | Before or after training or a match | "no drinking before a match" | labels on the phone, with V3 | medium | 3 |
| M13 | Before a flight or a journey | "not the night before I fly" | labels and trips on the phone | medium | 3 |
| M14 | Anything by name | "when it says Choir in my calendar" | the phone looks in its own titles | medium | 3 |
| M15 | At most N plans a day, week, weekend or month | "two a week is plenty" | counted, for one group or all | easy | 3 |
| M16 | Evenings in a row * | "not three nights running" | counted over days side by side | easy | 3 |
| M17 | Keep something free * | "one free weekend a month" | M15 turned around | easy | 3 |
| M18 | Long since, or just, met | "not the same people twice in a week" | last event with them | easy | 3 |
| M19 | A full day already * | "not if I've had four meetings" | events that day, counted | easy | 3 |
| M20 | Hours in all * | "at most ten hours of plans a week" | added up | easy | 3 |

M1 to M14 were in 68 of 280 sentences, and night shifts and "by name" were the largest of them.

### States you tell us once

Life has things no calendar holds. You say it once ("I have the children in even weeks", "I'm ill until Thursday", "Marco has his children this weekend"), it gets a name and days, and any rule can use it. Needed by 58 of 280, so this is worth more than it sounds.

| # | State | Someone says | Difficulty | Step |
| --- | --- | --- | --- | --- |
| S1 | The children are here or away | "only meet when I'm child-free" | medium | 2 |
| S2 | On call, duty weeks, a partner's shifts | "not when Freja is on call" | medium | 2 |
| S3 | A hard period: exams, a launch, a thesis | "only lunch while I'm revising" | medium | 2 |
| S4 | Ill, injured, pregnant, newborn | "nothing active until my knee is well" | medium | 2 |
| S5 | Training for something, a dry month, saving up | "no bars in January" | medium | 2 |
| S6 | Visitors, or living somewhere else a while | "not while my mother is staying" | medium | 2 |
| S7 | Something about a friend | "Ida is home from Oslo that week" | medium | 2 |

When a state has no days yet, we ask for them once. S4 and S7 can be about health or another person, so a state is stored only for the one who said it, is never shown to anyone else, and can have an end date that deletes it.

### What the event is

Planlæg already knows the type, the length and often the place. The AI already judges whether an event is late, has alcohol, needs travel or daylight, or is hard on the body.

| # | Test | Someone says | How | Needed | Difficulty | Step |
| --- | --- | --- | --- | --- | --- | --- |
| V1 | Type: dinner, lunch, coffee, drinks, party, sport, game, culture, walk, study, trip | "coffee any time, dinner only at weekends" | the type in Planlæg | 28 | easy | 4 |
| V2 | Length | "long things only on Saturdays" | the length in Planlæg | 5 | easy | 4 |
| V3 | Involves alcohol, a late night, exercise, travel or the outdoors | "nothing with alcohol before work" | the AI's event profile | 9 | medium | 4 |
| V4 | Where | "only in Copenhagen", "not at Jonas's" | the event's place, matched | 47 | medium | 4 |
| V5 | One-off, or every week | "nothing regular on Tuesdays" | the kind in Planlæg | 1 | easy | 4 |
| V6 | Online or in person * | "weeknights only if it's online" | the AI reads the event | not tested | medium | 4 |
| V7 | Staying overnight * | "no sleepovers on Sundays" | length and the AI | not tested | medium | 4 |
| V8 | Anything else the event's words tell | "only if it's free", "only where children are welcome", "not if I have to cook" | the AI answers yes, no or can't tell from name, place and note | 17 | medium | 4 |
| V9 | How long it takes to get there | "more than 40 minutes away only at weekends" | Apple's map on the server, from your home town (built, #305); from the thing before is left | 5 | hard | 7 |

V8 is the wide one: one test that takes any words, so nobody has to foresee price, dress code or the menu. The AI is asked once per event and only if someone's rule needs it.

### The world outside

| # | Test | Someone says | How | Needed | Difficulty | Step |
| --- | --- | --- | --- | --- | --- | --- |
| O1 | Sunny or cloudy | "barbecue only if it's sunny" | forecast | 20 with O2 | hard | 6 |
| O2 | Rain, snow or storm | "I don't cycle in the rain" | forecast | with O1 | hard | 6 |
| O3 | Temperature | "swimming only over 20 degrees" | forecast | 2 | hard | 6 |
| O4 | Wind | "no sailing over ten metres a second" | forecast | 2 | hard | 6 |
| O5 | A team plays at home | "not on match days" | a fixture list per club, kept by us | 20 for all of O5 to O9 | hard | 7 |
| O6 | Something big in town | "not during the festival" | dates added by hand for the well-known ones, otherwise a state (S) | | hard | 7 |
| O7 | Is the place open * | "only if the museum is open" | no source chosen | | hard | 7 |
| O8 | Trains and buses | "not if the last train has gone" | no source chosen; until then O9's way | | hard | 7 |
| O9 | Anything else out there | "if the sea is over 16 degrees" | asked of you (A) until it has a source | | hard | 7 |

### Ask me

Some answers are in nobody's computer. The rule then becomes a question at the right time, with Yes and No.

| # | Test | Someone says | Difficulty | Step |
| --- | --- | --- | --- | --- |
| A1 | Money | "only if I've been paid" | medium | 5 |
| A2 | A babysitter, a lift, a bed | "only if my sister can babysit" | medium | 5 |
| A3 | How I feel | "if I've slept properly" | medium | 5 |
| A4 | Somebody else's plans | "if Ben is driving" | medium | 5 |
| A5 | Any other question | whatever the AI can't place | medium | 5 |

## Combinations

Nothing here needs code of its own:

| Someone says | Built from |
| --- | --- |
| "Not with the football group without Anders on Fridays in April before five if it's sunny" | E1 + P1, P4, W1, W3, W2, O1 |
| "Weeknights only if it's coffee, under two hours and near me" | E1 + W1, except V1, V2, V4 |
| "No alcohol the night before a match, unless it's a birthday" | E1 + V3, M12, except V1 |
| "Child-free weekends are for the old gang first" | E3 + S1, W1, P1 |
| "Dinner with family once a month, and not in exam weeks" | E1 + P1, M15; E1 + P1, S3 |
| "If it's dark and raining I want it within twenty minutes" | E1 + W14, O2, V9 |
| "Never just me and Jonas, unless it's online" | E1 + P8, except V6 |
| "After a night shift only from 16:00, and nothing sporty" | E1 + M10, W2; E1 + M10, V3 |
| "Ask me first if it costs money in the last week before payday" | E4 + V8, W7 |
| "Yes to anything with my sister on a day off, if I've two days' warning" | E7 + P4, M2, W12 |
| "If the four of us haven't met for six weeks, find a Saturday" | E6 + P1, M18, W1 |
| "Outdoors only from May to September, over 15 degrees, and home before dark" | E1 + V3, except W3, O3, W14 |
| "Two evenings a week, but a third is fine if Ida is home from Oslo" | E1 + M15, except S7 |
| "Not the same people two weekends running unless someone has a birthday" | E1 + M18, W1, except V1 |

## The hard parts, and the way through

**The weather months ahead.** The forecast we looked at covers nine days. Until then the test is "don't know yet", which never takes a date away. We check again each day once the date is within reach, and tell you, privately, if your rule now says no. Better still, as a job of its own: a **rain date**. The group agrees a day and a reserve, and the forecast picks between them a few days before.

**Is Anders coming, before he has answered?** In the search, "coming" means "free then". After the vote it means what he answered. If he says no, your rule is checked again and only you are told: "Anders isn't coming. Do you still want to?" with a way to change your answer. We never say no for you.

**Rules that depend on each other.** You come only if Anders does, and he only if you do. Start with everyone who is free, apply the rules, and repeat until nothing changes. "Only if" rules can only take time away, so it always ends. Built and tested in step 2 (`whoComes.ts`). A search asks who is free moment by moment, not for the whole plan, so a date at the edge of someone's free time can be off; the answers settle it.

**A rule against a person.** "Not if Jonas is there" as a silent block has a problem: Jonas could work out from the missing dates that someone avoids him, and in a small group, who. Such a rule therefore tells you (E5) instead of blocking, and you decide. "Only if Anders is there" is fine as a block.

**What's in your calendar stays on your phone.** The phone answers M10 to M14 and sends only times, as it does today with busy times. Each rule shows this in one line.

**Friends' names and the AI.** The AI gets only the words you said and returns the name as you said it. We match it to your groups and friends, and show a short list to pick from when it could be two people.

**Days don't end at midnight.** A night out on a Friday ends on a Saturday. A day runs from 05:00 to 05:00, and a night shift belongs to the evening it began. The test version got this wrong at first, and "only Fridays" then refused every late Friday.

**Too many rules, no dates left.** Every rule shows the next dates it takes, before you save. When a search finds nothing, you are told which of your own rules stopped it, with a switch to set one aside this once. Others only see that nothing fits, as today.

**The AI gets it wrong.** It is asked three times at once, and our code compares what the three rules do to the same dates, not how they are worded. If they agree, the rule is shown. If they differ, the date they disagree about becomes the question: "You have a family lunch that Saturday. Does that count as your one thing?" Tried on 84 sentences, 24 of them new: about 7 in 100 single readings were wrong, 11 sentences had at least one wrong reading, comparing caught 9 of those, and one sentence was questioned without need. Of the two it missed, one could be read both ways, and the other shows that the comparison must try every test in the rule both true and false. Three readings cost about a third of a cent. The question itself has not been tried.

Six of those 11 came from tests that overlap: a birthday as a date or as a state, "one thing" as a plan or as anything in the calendar, "choir on Thursdays" as a Thursday or as a calendar event. Step 1 gives each of these one way to be said, and our code checks for the mix-ups we know. Corrections people make show where to look next; an eval case made from one is always rewritten with made-up details.

After that, the person is the last check. The plain sentence, the dates, and each part can be tapped and changed (the group, the hours). If a part didn't fit, we say which, and never drop it silently. A rule with a missing piece is sent back to the AI once before you see it.

**Older apps and the website.** The old list is replaced whole when an older app saves, so the new rules get a column of their own, as Tider du kan did. The server still turns rules into busy time, so older apps and the website obey them without an update. They can't send the event's type before searching, so V tests are "don't know yet" for them.

**The eight kinds we have** keep working unchanged and can still be set by hand. Step 1 tests that the new engine gives the same answers for them; only then do they move over.

**Trust and the law.** Each step that stores or sends something new updates the privacy policy, Your data, the export and, when the AI may see more, the consent version. States can say something about health, which the law guards more strictly, so step 2 starts with that text. Weather is asked for a town, never an address, and without saying who asks.

## The steps

Each can be released by itself. "Sayable" is how many of the 280 sentences could be said in full with everything up to that step.

| Step | What you get | Sayable | What it takes |
| --- | --- | --- | --- |
| 1 | **The foundation.** Tests, "or", "except", the plain sentence and the dates it takes. W1 to W14, P1 to P3, E1 to E3 | 24% | new column, new engine on the server, new AI instructions with eval cases, a new result screen in Dine regler |
| 2 | **People and states.** P4 to P7, S1 to S7 (built, #293) | 39% | checking again when someone answers; a small screen for states |
| 3 | **Your own calendar.** M1 to M20, P10. 3a (built, #294): what the server knows, M1 to M9, M15 to M20 and P10. 3b (built, #301): what only the phone knows, M10 to M14; "no drinking before a match" (M12) also needs V3, step 4 | 54% | the phone works out its tests and sends times |
| 4 | **The event.** V1 to V8, P9, P11 (built, #295) | 72% | Planlæg sends what it knows with the search; the AI reads the event when a rule needs it |
| 5 | **Ask me and tell me.** A1 to A5, E4, E5, P8 (built, #296; the pushes go under the switch for changed events) | 75% | the check that runs as dates come closer; two new kinds of push |
| 6 | **Weather.** O1 to O4 (built, #297; asks nobody until `WEATHER_CONTACT` is set, which is when MET's terms are accepted) | 82% | a forecast source, a store of forecasts, a home town |
| 7 | **The rest of the world.** W15 (built, #298). V9 (built, #305). O5 to O9 (#302) | 93% | one small job per source, each by itself |
| 8 | **Rules that act.** E9, E8, E6 and E7 (built, #299). E7 is the careful version: a yes is made ready, never sent by itself | 100% | most care: something happens without you pressing |
| Own jobs | Rain dates; changing a rule by talking; E10 and E11 | | |

- **Your Anders sentence** works in full after steps 1, 2 and 6. Weather in the search needs only step 1, and the daily check from step 5, so it can be moved up without harm.
- **Step 1 is the largest**, because everything after it only adds tests to it.
- **Step 8 is last on purpose.** A rule that hides a date by mistake costs a date; one that answers by mistake costs a friend some trust.

What each step needs from you: the deploy commands (a migration and functions), and trying it on your phone. Step 6 also needs you to read and accept the weather service's terms, since a person has to.

## Weather sources

| Source | Reach | Price | Terms |
| --- | --- | --- | --- |
| **MET Norway** (recommended) | nine days, anywhere | free, also for a business | name them as the source; calls must say which app it is, with a way to get in touch; store the answers rather than asking again |
| Apple WeatherKit | not checked | 500,000 calls a month with the developer membership | show Apple's mark and link |
| Open-Meteo | not checked | free only when not for business | would need a paid plan |

For school holidays, OpenHolidays was checked and does not cover Denmark. A table for each of the 98 municipalities was dropped too: they follow one pattern but for the winter holiday, which is in week 7 or 8, so `_shared/schoolHolidays.ts` works them out (checked against Copenhagen's plans for 2026/27 and 2027/28).

Read from: [MET's terms](https://docs.api.met.no/doc/TermsOfService), [MET's forecast](https://api.met.no/weatherapi/locationforecast/2.0/documentation), [WeatherKit](https://developer.apple.com/weatherkit/get-started/), [Open-Meteo's prices](https://open-meteo.com/en/pricing), [OpenHolidays' countries](https://openholidaysapi.org/Countries?languageIsoCode=EN).

## To decide

1. **Weather past the forecast:** the date stays open and you are told if it turns. (Recommended. The other way, refusing until we know, would take away nearly every date.)
2. **Anders says no after you said yes:** you are told and choose. (Recommended. The other way is that your answer changes by itself.)
3. **Rules against a person:** a private heads-up, never a silent block. (Recommended.)
4. **What a "plan" is in a count (M8, M15, M18, M20, decided for #294):** a date agreed in the app. "Anything in my calendar" is its own test (M3, M19), counted from busy times.
5. **P10 only the kind way round (decided for #294):** "only if someone I know is coming", where knowing is having been invited to an event together. Never a rule against new people.
