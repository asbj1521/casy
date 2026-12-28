/**
 * The browser tests' fake backend over HTTP, for the app's UI tests (#198):
 * the same made-up world, so native screens read what the web's tests read.
 * Bundled and started by scripts/native/ui-tests.sh. SLOW_ACTIONS (comma
 * separated) answer after a pause, to show what a screen does while it waits.
 * POST /reset starts the world again, for a test that changes it (leaving a
 * group, answering an invitation) so the next one finds it as it was; a body
 * of `{ friends: [...] }` starts it with those people beside Mia's friends in her groups, or in
 * place of one of them (`share` left out: she knows them, but they aren't friends),
 * `{ addedBy: true }` with Freja having put her in Løbeklubben (#334),
 * `{ busy: [...] }` with more in the others' calendars (#308),
 * `{ comesIn: [...] }` with that coming in when the group is refreshed (#309),
 * `{ admin: true }` with Mia an admin, `{ phones: true }` with phones for her to wake (#309), and `{ reviews: true }` with reports
 * waiting for her (e2e/adminReviews.ts), and
 * `{ calendars: "none" }` with nothing connected and `{ aiConsent: false }`
 * without the yes to the AI (#200), or `"old"` with one from before the newest wording (#310), and `{ outdated: true }` with every
 * app too old, so the page asks it to update (#281), and `{ phoneCalendar:
 * { externalId, name } }` with that calendar on this phone (the app's labels, #282),
 * and `{ ruleNotes: true }` with dates that no longer fit Mia's rules about who comes (#293),
 * `{ ruleYes: true }` with a yes ready to send (#299), `"five"` for five dates of
 * Brætspilsaften, `"outdated"` for none as a calendar is out of date,
 * and `{ ruleAsks: true }` with a question of hers and something she wanted to know (#296),
 * `{ store: "da" | "en", scene: "find" | "agreed" }` for the App Store's pictures (store-world.ts, #202),
 * `{ asked: true }` with a dinner Mia is asked to, `{ missing: true }` with Emil not on
 * the Julefrokost, and `{ clash: true }` with something new at the same time as it (#342, #343),
 * `{ blind: "asking" | "on" | "in" }` with a blind date for Fredagsbar (#311),
 * and `{ reasons: true }` with Freja and Oliver unable to make Mia's Biograf, both having said why (#66).
 *
 * POST /rules-reads makes the reads of what stands beside the rules (#303)
 * `{ as: "slow" }` or `{ as: "failing" }`, until the next reset.
 *
 * POST /offline drops every connection from the app unanswered (#313), as a phone
 * without internet has it: `{ on: true }`, until `{ on: false }` or the next reset.
 *
 * POST /someone makes a change as someone else would (#202): with `{ trips:
 * true }` two agreed events over several days, with `{ weekly: true }` the
 * agreed Løbetur every week (#94), otherwise a new vote from
 * Jonas waiting for Mia's answers, the pulse moved, and a broadcast on every
 * socket joined to a pulse topic. The socket is Realtime's, as much as
 * the app's live pulse speaks (PulseSocket.swift): the handshake, a join let
 * in when it carries a login, heartbeats answered, and the broadcast.
 *
 * It also stands in for Supabase Auth (#280): the web build the parity shots
 * compare against (`npm run ios:parity`) talks to this server from the app's
 * page, so it answers Mia's user, her token and signing out, with the CORS
 * headers a page on capacitor://localhost needs.
 */
import { createHash } from "node:crypto";
import { createServer } from "node:http";
import type { Duplex } from "node:stream";
import process from "node:process";

import { addReviews } from "../../e2e/adminReviews";
import { FakeBackend } from "../../e2e/backend";
import { CORS, session, user } from "../../e2e/session";
import {
  addBlindDate,
  addEventAsk,
  leaveEmilOut,
  DEFAULT_WORLD,
  makeWorld,
  mates,
  PEOPLE,
  drawBusy,
} from "../../e2e/world";
import { makeStoreWorld, type StoreScene } from "./store-world";

const PORT = Number(process.env.PORT ?? 4318);
const SLOW = new Set((process.env.SLOW_ACTIONS ?? "").split(",").filter(Boolean));
const PAUSE_MS = 3000;
const RULE_READS = new Set(["rules-all", "built", "states"]);
let ruleReads: "slow" | "failing" | null = null;
let offline = false;

let backend = new FakeBackend(makeWorld(DEFAULT_WORLD));

/** Three friends' phones, none heard from for days; Oliver's app is from before it could be woken. */
function adminPhones(): typeof backend.world.adminConnections {
  return [PEOPLE.sara, PEOPLE.jonas, PEOPLE.oliver].map((p) => ({
    id: `c-phone-${p.id}`,
    ownerId: p.id,
    ownerName: p.name,
    provider: "device",
    status: "connected",
    calendars: 2,
    createdAt: "2026-09-01T10:00:00.000Z",
    lastSyncedAt: "2026-10-01T10:00:00.000Z",
    lastSyncAttemptAt: "2026-10-01T10:00:00.000Z",
    syncError: null,
    needsReconnect: false,
    canWake: p !== PEOPLE.oliver,
    wokenAt: null,
    answeredAt: null,
  }));
}

createServer((request, response) => {
  const chunks: Buffer[] = [];
  request.on("data", (chunk: Buffer) => chunks.push(chunk));
  request.on("end", () => {
    const url = new URL(request.url ?? "/", `http://localhost:${PORT}`);
    const name = /^\/functions\/v1\/([^/]+)$/.exec(url.pathname)?.[1];
    const send = (status: number, json?: unknown) => {
      response.writeHead(status, { ...CORS, "Content-Type": "application/json" });
      response.end(json === undefined ? "" : JSON.stringify(json));
    };
    if (request.method === "OPTIONS") return send(204);
    const text = Buffer.concat(chunks).toString();
    if (url.pathname === "/someone") {
      const asked = (text ? JSON.parse(text) : {}) as {
        trips?: boolean;
        weekly?: boolean;
        /** A new plan in Jonas's calendar (#288), and everyone told that something changed. */
        jonasBusy?: { start: string; end: string };
        /** Tilde asks to be friends, says yes ("on") or is no longer one ("none") (#306). */
        tilde?: "asks" | "on" | "none";
      };
      const tilde = backend.world.friends.find((f) => f.profileId === "p-past");
      if (asked.tilde && tilde) {
        tilde.share = asked.tilde === "none" ? undefined : asked.tilde;
        backend.world.version++;
        broadcastPulse();
        return send(200, {});
      }
      if (asked.jonasBusy) {
        backend.world.moreBusy = [{ profileId: PEOPLE.jonas.id, ...asked.jonasBusy }];
        backend.world.version++;
        broadcastPulse();
        return send(200, {});
      }
      // Two agreed events over several days (#202): a weekend away and three weeks in Norway.
      const run = backend.world.events.find((e) => e.title === "Løbetur");
      if (asked.weekly && run && run.settings.kind === "single") {
        run.settings = { ...run.settings, repeat: { every: "week", clash: "meet" } };
        // As the server's check would leave it: Oliver can't on the 18th, the 25th is off.
        Object.assign(run, {
          seriesWeeks: [
            {
              start: "2026-10-18T07:00:00.000Z",
              end: "2026-10-18T08:30:00.000Z",
              cant: ["Oliver"],
              cancelled: false,
            },
            {
              start: "2026-10-25T08:00:00.000Z",
              end: "2026-10-25T09:30:00.000Z",
              cant: ["Oliver", "Freja"],
              cancelled: true,
            },
          ],
        });
        backend.world.version++;
        return send(200, {});
      }
      if (asked.trips && run) {
        const agreed = (id: string, title: string, start: string, end: string) => ({
          ...structuredClone(run),
          id,
          title,
          currentDate: { ...structuredClone(run.currentDate!), start, end },
        });
        backend.world.events.push(
          agreed(
            "ev-weekend",
            "Weekendtur",
            "2026-10-16T15:00:00.000Z",
            "2026-10-19T19:00:00.000Z",
          ),
          agreed("ev-norway", "Norge", "2026-11-02T07:00:00.000Z", "2026-11-22T18:00:00.000Z"),
        );
        backend.world.version++;
        return send(200, {});
      }
      const vote = backend.world.events.find((e) => e.id === "ev-boardgames");
      if (vote) {
        backend.world.events.push({
          ...structuredClone(vote),
          id: "ev-live",
          title: "Padel",
          candidates: vote.candidates.map((c) => ({ ...c, id: `${c.id}-live` })),
        });
      }
      backend.world.version++;
      broadcastPulse();
      return send(200, {});
    }
    if (url.pathname === "/rules-reads") {
      ruleReads = (JSON.parse(text) as { as: "slow" | "failing" }).as;
      return send(200, {});
    }
    if (url.pathname === "/offline") {
      offline = (JSON.parse(text) as { on: boolean }).on;
      return send(200, {});
    }
    if (offline && /^\/(auth|functions)\//.test(url.pathname)) return void request.socket.destroy();
    if (url.pathname === "/reset") {
      ruleReads = null;
      offline = false;
      const seed = (text ? JSON.parse(text) : {}) as {
        friends?: typeof backend.world.friends;
        /** Freja put Mia in Løbeklubben this morning (#334). */
        addedBy?: boolean;
        /** Mia hasn't been told about friends (#334): a new account, or one from before them. */
        untold?: "new" | "before";
        /** Mia has given no name, only the email address she signed in with. */
        unnamed?: boolean;
        /** More in the others' calendars than the world has (#308). */
        busy?: typeof backend.world.moreBusy;
        /** All-day events in Mia's own calendars, with the AI's guess (#310). */
        guessed?: typeof backend.world.guessed;
        /** In somebody's calendar once the group is refreshed: a phone woken (#309). */
        comesIn?: typeof backend.world.comesIn;
        /** Three phones in admin mode: two can be woken, one has an app too old for it (#309). */
        phones?: boolean;
        admin?: boolean;
        reviews?: boolean;
        calendars?: "none";
        aiConsent?: boolean | "old";
        outdated?: boolean;
        phoneCalendar?: { externalId: string; name: string };
        /** Kept entries (#279): what the person told the app, already there. */
        entries?: typeof backend.world.entries;
        reasons?: boolean;
        store?: "da" | "en";
        scene?: StoreScene;
        ruleNotes?: boolean;
        ruleAsks?: boolean;
        ruleYes?: boolean | "five" | "outdated";
        /** No groups yet, and no invitation to one (#339). */
        groups?: "none";
        /** These can't be reminded: no phone with notifications (#339). */
        noPhone?: string[];
        /** The Biograf vote's suggester is gone, with a no on every date (#339). */
        gone?: boolean;
        /** The Biograf vote's dates have all passed (#339). */
        ranOut?: boolean;
        /** No primary calendar: asked which one each time (#338). */
        primary?: "none";
        /** Freja has written where the run is, and a note (#340). */
        placed?: boolean;
        /** This many genveje already (#341). */
        presets?: number;
        /** A dinner Mia is asked to (#342). */
        asked?: boolean;
        /** Emil isn't on the Julefrokost, so he can be asked. */
        missing?: boolean;
        /** Something new is at the same time as the Julefrokost (#343). */
        clash?: boolean;
        /** "off": the groups have no blind dates (#311). */
        blind?: "asking" | "on" | "in" | "off";
      };
      backend = new FakeBackend(
        makeWorld({
          calendars: seed.calendars ?? DEFAULT_WORLD.calendars,
          groups: seed.groups ? "none" : DEFAULT_WORLD.groups,
        }),
      );
      drawBusy(null);
      if (seed.store) makeStoreWorld(backend.world, seed.store, seed.scene ?? "find");
      // Beside Mia's friends from her groups (#334), or in place of one of them.
      if (seed.friends) {
        const said = new Set(seed.friends.map((f) => f.profileId));
        backend.world.friends = [...mates().filter((f) => !said.has(f.profileId)), ...seed.friends];
      }
      if (seed.unnamed) backend.world.unnamed = true;
      if (seed.untold) {
        backend.world.findable = false;
        backend.world.beforeFriends = seed.untold === "before";
      }
      if (seed.addedBy) {
        backend.world.groups[1].addedBy = {
          profileId: "p-freja",
          name: "Freja",
          at: "2026-10-07T07:10:00.000Z",
        };
      }
      if (seed.busy) backend.world.moreBusy = seed.busy;
      if (seed.blind === "off") for (const g of backend.world.groups) g.blindDates = false;
      else if (seed.blind) addBlindDate(backend.world, seed.blind);
      if (seed.asked) addEventAsk(backend.world);
      if (seed.missing) leaveEmilOut(backend.world);
      if (seed.clash) backend.world.events.find((e) => e.id === "ev-party")!.clash = true;
      if (seed.guessed) backend.world.guessed = seed.guessed;
      if (seed.comesIn) backend.world.comesIn = seed.comesIn;
      if (seed.phones) backend.world.adminConnections = adminPhones();
      if (seed.admin) backend.world.admin = "current";
      if (seed.reviews) addReviews(backend.world);
      if (seed.aiConsent === false) backend.world.aiConsent = false;
      if (seed.aiConsent === "old") backend.world.aiConsentOld = true;
      if (seed.outdated) backend.world.minAppVersion = "999.0.0";
      if (seed.entries) backend.world.entries = seed.entries;
      if (seed.noPhone) backend.world.noPhone = seed.noPhone;
      if (seed.primary) backend.world.primary = null;
      const run = backend.world.events.find((e) => e.id === "ev-run");
      if (seed.placed && run) {
        run.place = "Fælledparken, indgangen ved Trianglen";
        run.note = "Vi mødes ved løveporten. Tag vand med, og sig til, hvis du bliver forsinket.";
      }
      for (let i = 1; i <= (seed.presets ?? 0); i++) {
        backend.world.presets.push({
          id: `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
          name: `Padel ${i}`,
          plan: { v: 1, settings: {}, times: [], extras: {} },
          updatedAt: "2026-10-01T08:00:00.000Z",
          pictureUrl: null,
        });
      }
      // Nor invited to any, so the home page leads on to making one.
      if (seed.groups) backend.world.invitations = [];
      const cinema = backend.world.events.find((e) => e.id === "ev-cinema");
      if (seed.gone && cinema) {
        cinema.createdBy = { id: null, name: "Sofie", isYou: false, gone: true };
        for (const date of cinema.candidates) {
          for (const i of cinema.invitees) date.answers[i.profileId] = "accepted";
          date.answers[PEOPLE.freja.id] = "declined";
        }
      }
      if (seed.ranOut && cinema) {
        cinema.status = "no_date";
        cinema.updatedAt = "2026-10-06T18:00:00.000Z";
        cinema.candidates.forEach((date, i) => {
          date.start = `2026-10-0${i + 2}T17:00:00.000Z`;
          date.end = `2026-10-0${i + 2}T20:00:00.000Z`;
        });
      }
      if (seed.reasons && cinema) {
        cinema.reasons = [
          { profileId: PEOPLE.freja.id, kind: "work", line: "Jeg har eksamen de næste to uger" },
          { profileId: PEOPLE.oliver.id, kind: "late", line: null },
        ];
        for (const r of cinema.reasons) cinema.candidates[1].answers[r.profileId] = "declined";
      }
      if (seed.ruleNotes) {
        const say = "Aldrig, undtagen når Freja kommer";
        for (const event of backend.world.events) {
          const date = event.candidates[0] ?? event.currentDate;
          if (date) event.ruleNotes = [{ dateId: date.id, say, missing: ["Freja"] }];
        }
      }
      if (seed.ruleAsks) {
        for (const event of backend.world.events) {
          const date = event.candidates[0] ?? event.currentDate;
          if (!date) continue;
          event.ruleAsks = [
            { dateId: date.id, kind: "tell", say: "dagen før en eksamen" },
            { dateId: date.id, kind: "question", say: "", question: "Har du fået løn?" },
          ];
        }
      }
      // A yes ready for all but the last date of each vote (#299).
      if (seed.ruleYes) {
        for (const event of backend.world.events) {
          const ids = event.candidates.map((c) => c.id).slice(0, -1);
          if (event.status !== "pending" || ids.length === 0) continue;
          if (seed.ruleYes === "outdated") event.ruleYesOff = "outdated";
          else event.ruleYes = ids;
        }
        const games = backend.world.events.find((e) => e.id === "ev-boardgames");
        if (seed.ruleYes === "five" && games) {
          const last = games.candidates[games.candidates.length - 1];
          for (const day of ["22", "24"]) {
            games.candidates.push({
              ...last,
              id: `d-bg-oct-${day}`,
              start: `2026-10-${day}T17:00:00.000Z`,
              end: `2026-10-${day}T20:00:00.000Z`,
              answers: {},
            });
          }
          games.ruleYes = games.candidates.map((c) => c.id);
        }
      }
      // The app's own labels test (#282, TestPhone.swift): a calendar it made on the
      // simulator, listed as this phone's under its EventKit id.
      if (seed.phoneCalendar) {
        backend.world.connections.push({
          ...backend.world.connections[0],
          id: "conn-phone",
          provider: "device",
          account_label: "iPhone",
          calendar_sources: [
            {
              ...backend.world.connections[0].calendar_sources[0],
              id: "cal-phone",
              display_name: seed.phoneCalendar.name,
              external_id: seed.phoneCalendar.externalId,
              // New on the phone: nobody has sorted it, so the app's AI sorting asks (#118).
              purpose: null,
              purpose_source: null,
            },
          ],
        });
      }
      return send(200, {});
    }
    // What a parity test (#280) hands the app (-casyWebSession) to put in the
    // page's storage before it loads: Mia's session under the web build's key
    // (authOptions in src/lib/supabase.ts, for http://localhost:4318), and her
    // Apple account remembered as this phone's (src/lib/phoneCalendar.ts), as
    // after connecting it, so the page shows her month, not the import step.
    if (url.pathname === "/parity/session") {
      // The connection it names this phone's, as the real server knows the phone by its id.
      backend.world.phoneConnection = "conn-apple";
      return send(200, {
        "sb-localhost-auth-token": JSON.stringify(session()),
        [`casy-phone-calendar:${user.id}`]: "conn-apple",
      });
    }
    if (url.pathname === "/auth/v1/user") return send(200, user);
    if (url.pathname === "/auth/v1/logout") return send(204);
    if (url.pathname === "/auth/v1/token") {
      // Someone else on Mia's phone (#312): Oda, new here, with no calendars and no groups.
      const { email } = (text ? JSON.parse(text) : {}) as { email?: string };
      if (email !== "oda@eksempel.dk") {
        if (!backend.world.groups.length) backend = new FakeBackend(makeWorld(DEFAULT_WORLD));
        return send(200, session());
      }
      backend = new FakeBackend(makeWorld({ calendars: "none", groups: "none" }));
      return send(200, session({ id: "p-oda", email }));
    }
    // An auth email's link used (#202): "expired" is one used already, anything else signs Mia in.
    if (url.pathname === "/auth/v1/verify") {
      const { token_hash } = (text ? JSON.parse(text) : {}) as { token_hash?: string };
      return token_hash === "expired"
        ? send(403, { code: "otp_expired", msg: "Email link is invalid or has expired" })
        : send(200, session());
    }
    if (!name) return send(404, { error: "Not a function" });
    const body = text ? (JSON.parse(text) as Record<string, unknown>) : {};
    const ruleRead = name === "account" && RULE_READS.has(String(body.action));
    if (ruleRead && ruleReads === "failing") return send(500, { error: "Something went wrong" });
    const answer = backend.answer({ name, params: url.searchParams, body });
    console.log(
      `${name} ${String(body.action ?? "")} ${String(body.kind ?? "")} ${String(body.on ?? "")}`,
    );
    setTimeout(
      () => send(answer.status, answer.json),
      // The AI takes its time, so the app's filling in of Dine regler (#66) has a wait to play over.
      name === "rules-ai"
        ? 2000
        : (typeof body.action === "string" && SLOW.has(body.action)) ||
            (ruleRead && ruleReads === "slow")
          ? PAUSE_MS
          : 0,
    );
  });
})
  .on("upgrade", (request, socket: Duplex) => {
    const key = request.headers["sec-websocket-key"];
    if (!request.url?.startsWith("/realtime/v1/websocket") || typeof key !== "string") {
      socket.destroy();
      return;
    }
    const accept = createHash("sha1")
      .update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`)
      .digest("base64");
    socket.write(
      "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
        `Sec-WebSocket-Accept: ${accept}\r\n\r\n`,
    );
    const live: LiveSocket = { socket, topics: new Set() };
    sockets.add(live);
    let pending = Buffer.alloc(0);
    socket.on("data", (chunk: Buffer) => {
      pending = Buffer.concat([pending, chunk]);
      for (;;) {
        const frame = readFrame(pending);
        if (!frame) break;
        pending = pending.subarray(frame.length);
        if (frame.opcode === 8) {
          socket.end();
          return;
        }
        if (frame.opcode === 1 || frame.opcode === 2) answerSocket(live, frame.payload.toString());
      }
    });
    socket.on("close", () => sockets.delete(live));
    socket.on("error", () => sockets.delete(live));
  })
  .listen(PORT, () => console.log(`fake backend on ${PORT}`));

interface LiveSocket {
  socket: Duplex;
  topics: Set<string>;
}

const sockets = new Set<LiveSocket>();

/** One frame from a client (always masked), or nothing until it has all arrived. */
function readFrame(data: Buffer): { opcode: number; payload: Buffer; length: number } | null {
  if (data.length < 2) return null;
  const opcode = data[0] & 0x0f;
  let size = data[1] & 0x7f;
  let offset = 2;
  if (size === 126) {
    if (data.length < 4) return null;
    size = data.readUInt16BE(2);
    offset = 4;
  } else if (size === 127) {
    if (data.length < 10) return null;
    size = Number(data.readBigUInt64BE(2));
    offset = 10;
  }
  const masked = (data[1] & 0x80) !== 0;
  const mask = masked ? data.subarray(offset, offset + 4) : null;
  if (masked) offset += 4;
  if (data.length < offset + size) return null;
  const payload = Buffer.from(data.subarray(offset, offset + size));
  if (mask) for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
  return { opcode, payload, length: offset + size };
}

function sendText(socket: Duplex, text: string) {
  const body = Buffer.from(text);
  const head =
    body.length < 126
      ? Buffer.from([0x81, body.length])
      : Buffer.from([0x81, 126, body.length >> 8, body.length & 0xff]);
  socket.write(Buffer.concat([head, body]));
}

/** Realtime's answers: a join with a login let in, a heartbeat answered. */
function answerSocket(live: LiveSocket, text: string) {
  const message = JSON.parse(text) as {
    topic: string;
    event: string;
    payload: { access_token?: string };
    ref: string | null;
    join_ref?: string;
  };
  const reply = (status: string) =>
    sendText(
      live.socket,
      JSON.stringify({
        topic: message.topic,
        event: "phx_reply",
        payload: { status, response: {} },
        ref: message.ref,
        join_ref: message.join_ref ?? message.ref,
      }),
    );
  if (message.event === "phx_join") {
    if (!message.payload.access_token) return reply("error");
    live.topics.add(message.topic);
    return reply("ok");
  }
  if (message.event === "heartbeat") reply("ok");
}

/** Every pulse topic joined told something changed (a test's app may be Mia or "test-user"). */
function broadcastPulse() {
  for (const live of sockets) {
    const topic = [...live.topics].find((t) => t.startsWith("realtime:pulse:"));
    if (!topic) continue;
    sendText(
      live.socket,
      JSON.stringify({
        topic,
        event: "broadcast",
        payload: { type: "broadcast", event: "pulse", payload: {} },
        ref: null,
      }),
    );
  }
}
