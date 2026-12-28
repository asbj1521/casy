import { useState, type ReactNode } from "react";
import { Link, Navigate } from "react-router-dom";
import { useMutation, useQuery } from "@tanstack/react-query";
import { Download, Loader2 } from "lucide-react";

import { downloadMyData, myDataQuery, type MyData } from "@/api/account";
import { PROVIDER_BRANDS } from "@/components/calendarProviders";
import { AiConsentConfirm, AiConsentFootnote, AiConsentRow } from "@/components/profile/AiConsent";
import { ListGroup, ListRow } from "@/components/ui/ListGroup";
import Notice from "@/components/ui/Notice";
import { useSignedInUser } from "@/context/auth";
import { useAiConsentControl, type AiConsentControl } from "@/hooks/useAiConsentSetting";
import { useAiTester } from "@/hooks/useAiAllowed";
import { labelBookQuery } from "@/hooks/useEventLabels";
import { LOCALE, useLang, useT, type Lang } from "@/i18n/lang";
import { formatDate, formatTime } from "@/lib/format";
import { sheetAddress } from "@/lib/profileScreens";
import { useLabelStatus, useTripStatus } from "@/lib/labelStatus";
import { useResetTrips, useTrips } from "@/hooks/useTrips";
import { isNativeApp } from "@/lib/nativeApp";
import { cn } from "@/lib/utils";
import { APP_TIME_ZONE } from "@/lib/zone";
import BlockedPeople from "@/components/safety/BlockedPeople";

/** "1 Sept 2026" / "1. sep. 2026". */
function day(iso: string, lang: Lang): string {
  return new Date(iso).toLocaleDateString(LOCALE[lang], {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: APP_TIME_ZONE,
  });
}

/** A stored busy time as it is: "Fri 9 Oct · 18:00-20:00", or across days, both ends in full. */
function storedSpan(start: string, end: string, lang: Lang): string {
  const sameDay = new Date(start).toDateString() === new Date(Date.parse(end) - 1).toDateString();
  return sameDay
    ? `${formatDate(start, lang)} · ${formatTime(start)}-${formatTime(end)}`
    : `${formatDate(start, lang)} ${formatTime(start)} ${lang === "da" ? "til" : "to"} ${formatDate(end, lang)} ${formatTime(end)}`;
}

/**
 * Your data's address (/profile/data): everything the app holds about you,
 * shown as a screen in the Profil sheet (#174, MyDataContent).
 */
export default function MyData() {
  return <Navigate to={sheetAddress("data")} replace />;
}

/**
 * What Your data shows, in the Profil sheet (#174): in the order and words of
 * the privacy policy's "What Casy stores", read fresh from the server each
 * time, and a copy to download.
 */
export function MyDataContent() {
  const t = useT();
  return (
    <>
      <p className="mt-1 text-sm text-muted-foreground">
        {t.myData.intro(
          <Link to="/privacy" className="font-medium text-foreground underline underline-offset-2">
            {t.myData.privacyLink}
          </Link>,
        )}
      </p>
      <DataLists />
    </>
  );
}

function DataLists() {
  const t = useT();
  const userId = useSignedInUser().id;
  const { data, isPending, isError } = useQuery(myDataQuery(userId));
  const download = useMutation({ mutationFn: downloadMyData });
  // The AI consent switch: at the top while it is off, in the AI list once on.
  const consent = useAiConsentControl();

  if (isPending) {
    return (
      <p className="mt-6 flex items-center gap-2 text-sm text-muted-foreground">
        <Loader2 className="h-4 w-4 animate-spin" />
        {t.myData.loading}
      </p>
    );
  }
  if (isError) {
    return (
      <Notice tone="error" className="mt-6">
        {t.api.loadMyData}
      </Notice>
    );
  }

  return (
    <>
      {!consent.consented && (
        <ListGroup title={t.aiConsent.group} footnote={<AiConsentFootnote control={consent} />}>
          <AiConsentRow
            control={consent}
            detail={data.ai.consent ? t.myData.aiConsentAgain : t.aiConsent.rowOff}
          />
        </ListGroup>
      )}
      <AccountPart data={data} />
      <CalendarsPart data={data} />
      <BusyPart data={data} />
      <GroupsPart data={data} />
      <EventsPart data={data} consent={consent} />
      <CredentialsPart data={data} />
      <BlockedPeople />

      <ListGroup>
        <ListRow
          leading={
            download.isPending ? (
              <Loader2 className="h-5 w-5 shrink-0 animate-spin text-primary" />
            ) : (
              <Download className="h-5 w-5 shrink-0 text-primary" />
            )
          }
          tone="primary"
          label={download.isPending ? t.myData.downloading : t.myData.download}
          detail={t.myData.downloadDetail}
          onClick={download.isPending ? undefined : () => download.mutate()}
        />
      </ListGroup>
      {download.isError && (
        <Notice tone="error" bare className="mt-2">
          {download.error.message}
        </Notice>
      )}
    </>
  );
}

/**
 * A list of this many rows or more is folded away behind one row that opens
 * it, so the page stays short (Your data lists every account, calendar and
 * group, which can run long).
 */
const FOLD_FROM = 5;

/**
 * Rows inside a list: shown as they are while there are few, behind a row
 * that opens them from FOLD_FROM on. `summary` says what is in them.
 */
function FoldedRows({
  count,
  summary,
  children,
}: {
  count: number;
  summary: string;
  children: ReactNode;
}) {
  const [open, setOpen] = useState(false);
  if (count < FOLD_FROM) return <>{children}</>;
  return (
    <>
      <ListRow label={summary} expanded={open} onClick={() => setOpen(!open)} />
      {open && children}
    </>
  );
}

/** A row with a value on the right that may be long (an email): it wraps rather than hiding. */
function Fact({ label, value, detail }: { label: string; value: ReactNode; detail?: string }) {
  return (
    <ListRow
      label={label}
      detail={detail}
      value={<span className="block max-w-[14rem] truncate text-right sm:max-w-xs">{value}</span>}
    />
  );
}

function AccountPart({ data }: { data: MyData }) {
  const t = useT();
  const { lang } = useLang();
  const { account } = data;
  const w = t.myData;
  return (
    <ListGroup title={w.account}>
      <Fact label={w.email} value={account.email ?? "-"} />
      <Fact
        label={w.name}
        value={account.name ?? w.nameNotYet}
        detail={account.name ? (account.nameIsCustom ? w.nameCustom : w.nameFromLogin) : undefined}
      />
      {account.findableSince &&
        (account.searchable === false ? (
          <Fact label={t.friends.searchable} value={w.off} />
        ) : (
          <Fact label={t.friends.findableInData} value={day(account.findableSince, lang)} />
        ))}
      <Fact label={w.picture} value={account.picture ? w.pictureKept : w.pictureNone} />
      <Fact
        label={w.signIn}
        value={account.signIn.map((m) => w.signInMethods[m] ?? m).join(", ") || "-"}
        detail={account.appleToken ? w.appleToken : undefined}
      />
      {/* Only for someone with notifications: nothing is kept for anyone else. */}
      {(account.push.devices > 0 || account.push.off.length > 0) && (
        <Fact
          label={w.push}
          value={account.push.devices > 0 ? w.pushOn(account.push.devices) : w.pushOff}
          detail={w.pushDetail}
        />
      )}
      <Fact
        label={w.emailLanguage}
        value={(account.language && w.languages[account.language]) || w.languages.da}
        detail={account.language ? undefined : w.languageDefault}
      />
      {account.createdAt && <Fact label={w.created} value={day(account.createdAt, lang)} />}
    </ListGroup>
  );
}

function CalendarsPart({ data }: { data: MyData }) {
  const t = useT();
  const { lang } = useLang();
  const w = t.myData;
  const [open, setOpen] = useState(false);
  if (data.calendars.length === 0) {
    return (
      <ListGroup title={w.calendars}>
        <ListRow label={w.noCalendars} />
      </ListGroup>
    );
  }
  // Every account and every calendar is a row: a long list folds away.
  const calendarCount = data.calendars.reduce((n, a) => n + a.calendars.length, 0);
  const folded = data.calendars.length + calendarCount >= FOLD_FROM;
  return (
    <>
      {folded && (
        <ListGroup title={w.calendars}>
          <ListRow
            label={`${w.accountsCount(data.calendars.length)}, ${t.counts.calendars(calendarCount)}`}
            expanded={open}
            onClick={() => setOpen(!open)}
          />
        </ListGroup>
      )}
      {(!folded || open) &&
        data.calendars.map((account, i) => {
          const brand = PROVIDER_BRANDS[account.provider];
          return (
            <ListGroup
              key={i}
              title={!folded && i === 0 ? w.calendars : undefined}
              className={!folded || i > 0 ? "mt-3" : undefined}
            >
              <ListRow
                leading={
                  <span
                    className={cn(
                      "flex h-9 w-9 shrink-0 items-center justify-center rounded-full",
                      brand.badgeClass,
                    )}
                  >
                    {brand.icon}
                  </span>
                }
                label={account.label ?? t.providers[account.provider].label}
                detail={[
                  t.providers[account.provider].label,
                  w.connectedOn(day(account.connectedAt, lang)),
                  account.phoneKey && w.phoneKey,
                ]
                  .filter(Boolean)
                  .join(" · ")}
              />
              {account.calendars.map((c, j) => (
                <ListRow
                  key={j}
                  label={c.customName ? `${c.customName} (${c.name ?? ""})` : (c.name ?? "-")}
                  detail={[
                    c.purpose
                      ? `${c.categoryName ?? t.categories[c.purpose]}${c.purposeGuessed ? ` (${t.aiPlan.guessed})` : ""}`
                      : null,
                    t.calendarView.priorities[c.priority],
                    c.included ? null : w.notCounted,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                  value={t.counts.busyBlocks(c.busyCount)}
                />
              ))}
            </ListGroup>
          );
        })}
      <ListGroup className="mt-3">
        <Fact label={w.primary} value={data.primary?.calendar ?? w.primaryNone} />
        <Fact label={w.autoAdd} value={data.primary?.autoAdd ? w.on : w.off} />
      </ListGroup>
    </>
  );
}

function BusyPart({ data }: { data: MyData }) {
  const t = useT();
  const { lang } = useLang();
  const w = t.myData;
  const { busy } = data;
  return (
    <>
      <ListGroup title={w.busy}>
        <Fact label={w.busyCount} value={busy.count} />
        <Fact label={w.toldCasy} value={data.toldCasy.count} />
        {busy.first && <Fact label={w.busyFrom} value={day(busy.first, lang)} />}
        {busy.last && <Fact label={w.busyTo} value={day(busy.last, lang)} />}
      </ListGroup>
      {busy.next.length > 0 && (
        <ListGroup title={w.busyNext} footnote={w.busyNote} className="mt-3">
          {busy.next.map((b, i) => (
            <ListRow key={i} label={storedSpan(b.start, b.end, lang)} />
          ))}
        </ListGroup>
      )}
    </>
  );
}

function GroupsPart({ data }: { data: MyData }) {
  const t = useT();
  const w = t.myData;
  return (
    <ListGroup title={w.groups}>
      {data.groups.length === 0 && <ListRow label={w.noGroups} />}
      <FoldedRows count={data.groups.length} summary={w.groupsCount(data.groups.length)}>
        {data.groups.map((g, i) => (
          <ListRow
            key={i}
            label={g.name}
            detail={
              g.description || g.primeDates === false ? (
                <>
                  <span className="block truncate">
                    {w.groupDetail(t.counts.members(g.members), g.createdByYou)}
                  </span>
                  {g.description && <span className="block truncate">{g.description}</span>}
                  {/* Your own choice for the group (#171), kept on your membership. */}
                  {g.primeDates === false && <span className="block truncate">{t.blind.off}</span>}
                </>
              ) : (
                w.groupDetail(t.counts.members(g.members), g.createdByYou)
              )
            }
          />
        ))}
      </FoldedRows>
      <Fact
        label={w.inviteLinks}
        value={w.inviteLinksValue(data.inviteLinks.made, data.inviteLinks.active)}
      />
      <Fact
        label={w.invitationsToYou}
        value={w.invitationsToYouValue(data.invitations.pending, data.invitations.declined)}
      />
      <Fact label={w.invitationsSent} value={data.invitations.sent} />
      <Fact label={w.emailLookups} value={data.emailLookups} detail={w.emailLookupsDetail} />
      {(data.friendLinks?.made ?? 0) > 0 && (
        <Fact
          label={t.friends.linksInData}
          value={w.inviteLinksValue(data.friendLinks!.made, data.friendLinks!.active)}
        />
      )}
      {(data.friends?.count ?? 0) > 0 && (
        <Fact label={t.friends.inData} value={data.friends?.count} />
      )}
      {(data.calendarShares?.sharing ?? 0) > 0 && (
        <Fact label={t.friends.sharingInData} value={data.calendarShares!.sharing} />
      )}
      {(data.calendarShares?.asked ?? 0) + (data.calendarShares?.asking ?? 0) > 0 && (
        <Fact
          label={t.friends.asksInData}
          value={data.calendarShares!.asked + data.calendarShares!.asking}
        />
      )}
      {(data.peopleSearches ?? 0) > 0 && (
        <Fact label={t.friends.searchesInData} value={data.peopleSearches} />
      )}
      {(data.groupsLeft?.count ?? 0) > 0 && (
        <Fact label={t.friends.leftInData} value={data.groupsLeft!.count} />
      )}
      {(data.blindDates?.count ?? 0) > 0 && (
        <Fact label={t.blind.inData} value={data.blindDates!.count} />
      )}
      {(data.eventAsks?.count ?? 0) > 0 && (
        <Fact label={t.joining.inData} value={data.eventAsks!.count} />
      )}
      {(data.eventClashes?.count ?? 0) > 0 && (
        <Fact label={t.joining.clashInData} value={data.eventClashes!.count} />
      )}
      {data.safety.reportsSent > 0 && (
        <Fact label={w.reportsSent} value={data.safety.reportsSent} />
      )}
    </ListGroup>
  );
}

/** How many events this phone has labels for (#112): kept on the phone, so counted there. */
function LabelsOnPhone() {
  const w = useT().myData;
  const user = useSignedInUser();
  const { data: book } = useQuery(labelBookQuery(user.id));
  // Why labelling is or isn't running (labelStatus.ts): for testers and admins,
  // and in a development build, where it is what a developer needs to see.
  const status = useLabelStatus();
  const tester = useAiTester();
  // Trip detection (#115), for testing: what it found, and a way to be asked again.
  const { detected } = useTrips();
  const resetTrips = useResetTrips();
  const [reset, setReset] = useState(false);
  const tripStatus = useTripStatus();
  return (
    <>
      <Fact label={w.labels} value={book ? Object.keys(book).length : 0} />
      {(tester || import.meta.env.DEV) && (
        <li className="break-words px-4 py-3 text-xs text-muted-foreground">labelling: {status}</li>
      )}
      {(tester || import.meta.env.DEV) && (
        <li className="flex items-center justify-between gap-3 px-4 py-3 text-xs text-muted-foreground">
          <span className="break-words">
            trips: {detected.trips.length} found ({detected.trips.filter((x) => x.accepted).length}{" "}
            accepted), {detected.questions.length} questions
          </span>
          <button
            type="button"
            onClick={() => {
              resetTrips();
              setReset(true);
            }}
            className="shrink-0 font-semibold text-primary"
          >
            {reset ? "reset, reading again" : "reset trips"}
          </button>
        </li>
      )}
      {(tester || import.meta.env.DEV) && (
        <li className="break-words px-4 py-3 text-xs text-muted-foreground">
          trip reading: {tripStatus}
        </li>
      )}
    </>
  );
}

function EventsPart({ data, consent }: { data: MyData; consent: AiConsentControl }) {
  const { lang } = useLang();
  const t = useT();
  const w = t.myData;
  const given = data.ai.consent;
  // Once on, the switch is a row here; while off it is at the top of the page.
  const consentRow = consent.consented;
  return (
    <>
      <ListGroup title={w.events}>
        <Fact label={w.invitedTo} value={data.events.invitedTo} />
        <Fact label={w.suggested} value={data.events.suggested} />
        <Fact label={w.answers} value={data.events.answers} />
        <Fact label={w.declined} value={data.events.declined} />
        {data.events.weeksCant ? <Fact label={w.weeksCant} value={data.events.weeksCant} /> : null}
        <Fact label={w.shortcuts} value={data.shortcuts.count} />
        <Fact label={w.shortcutPictures} value={data.shortcuts.pictures ?? 0} />
        <Fact label={w.groupPictures} value={data.groupPictures?.count ?? 0} />
      </ListGroup>
      <ListGroup title={w.entries}>
        <Fact label={w.entriesAdded} value={data.calendarEntries.added} />
        <Fact label={w.entriesDeleted} value={data.calendarEntries.deletedByYou} />
      </ListGroup>
      <ListGroup title={w.ai} footnote={isNativeApp ? `${w.aiNote} ${w.labelsNote}` : w.aiNote}>
        {consentRow && (
          <AiConsentRow
            control={consent}
            detail={given?.current ? w.aiConsentOn(day(given.givenAt, lang)) : t.aiConsent.rowOn}
          />
        )}
        {isNativeApp && <LabelsOnPhone />}
        <Fact label={w.aiCalls} value={data.ai.calls} />
      </ListGroup>
      {consentRow && <AiConsentConfirm control={consent} />}
    </>
  );
}

function CredentialsPart({ data }: { data: MyData }) {
  const t = useT();
  const w = t.myData;
  if (data.calendars.length === 0) return null;
  return (
    <ListGroup title={w.credentials} footnote={w.credentialsNote}>
      <FoldedRows count={data.calendars.length} summary={w.accountsCount(data.calendars.length)}>
        {data.calendars.map((account, i) => (
          <ListRow
            key={i}
            label={account.label ?? t.providers[account.provider].label}
            detail={account.credential ? w.credentialKinds[account.credential] : w.credentialNone}
          />
        ))}
      </FoldedRows>
    </ListGroup>
  );
}
