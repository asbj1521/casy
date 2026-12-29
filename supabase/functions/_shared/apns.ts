/**
 * Sending a push notification to an iPhone (#139): Apple Push Notification
 * service, over HTTP/2, authorised by a JWT signed with the APNs key from the
 * developer account (appleJwt.ts). Apple wants that token reused for 20 to
 * 60 minutes, not made per push, so it is kept for 40.
 *
 * A token belongs to one of APNs' two servers: an app run from Xcode gets a
 * sandbox token, TestFlight and the App Store a production one, and the page
 * can't tell which it has. So a token is tried on the server it last worked
 * on (production first when there is none), and on the other when Apple says
 * it doesn't know it (BadDeviceToken), or the key is made for the other
 * server only (BadEnvironmentKeyInToken); `deliver` answers which one took it.
 *
 * Only a token Apple says is gone (410, Unregistered), or one neither server
 * knows, counts as gone, and its phone is forgotten. A key one server refuses
 * is the key's fault, not the phone's (#262: a key made for the sandbox only
 * silently lost every TestFlight and App Store phone, which registered again
 * on the next open and never got a thing): that fails, said in the log.
 */
import { signAppleJwt } from "./appleJwt.ts";
import { APPLE_CLIENT_ID } from "./appleSignIn.ts";
import { requireEnv } from "./env.ts";

export type ApnsEnvironment = "production" | "sandbox";

const HOSTS: Record<ApnsEnvironment, string> = {
  production: "https://api.push.apple.com",
  sandbox: "https://api.sandbox.push.apple.com",
};

/** How long one provider token is used before a new one is made. */
const TOKEN_REUSE_MS = 40 * 60_000;
/** A notification Apple couldn't deliver at once is dropped after this. */
const KEEP_TRYING_S = 24 * 3600;
/** One that only wakes the phone is of no use once whoever is planning is done. */
const WAKE_FOR_S = 30 * 60;

/** The APNs key, from the developer account. */
export interface ApnsKey {
  teamId: string;
  keyId: string;
  /** The .p8 file's contents (PEM), as downloaded. */
  privateKey: string;
}

export function apnsKeyFromEnv(): ApnsKey {
  return {
    teamId: requireEnv("APPLE_TEAM_ID"),
    keyId: requireEnv("APNS_KEY_ID"),
    privateKey: requireEnv("APNS_KEY"),
  };
}

let cached: { keyId: string; token: string; until: number } | null = null;

/** The token APNs takes as authorisation, made again every 40 minutes. */
export async function providerToken(key: ApnsKey, now = Date.now()): Promise<string> {
  if (cached && cached.keyId === key.keyId && cached.until > now) return cached.token;
  const token = await signAppleJwt(key.privateKey, "APNS_KEY", key.keyId, {
    iss: key.teamId,
    iat: Math.floor(now / 1000),
  });
  cached = { keyId: key.keyId, token, until: now + TOKEN_REUSE_MS };
  return token;
}

/** Forget the provider token kept (tests, and after Apple refused it). */
export function forgetProviderToken(): void {
  cached = null;
}

/** The buttons a notification can have (#344); the app has each one's words (PushAnswer.swift). */
export type PushAnswerKind = "vote" | "ready" | "blind" | "ask" | "clash";

/** What a notification's buttons answer. An app that doesn't know them shows none. */
export interface PushAnswer {
  kind: PushAnswerKind;
  /** Whose it is: never answered by somebody else signed in on the phone since. */
  who: string;
  event?: string;
  blind?: string;
  /** The vote's dates it answers. */
  dates?: string[];
}

/** What a notification says, and where a tap on it leads in the app. */
export interface PushMessage {
  title: string;
  body: string;
  /** A path in the app ("/events/…/dates"), opened on a tap. */
  url?: string;
  /** Notifications about the same thing are grouped under it on the lock screen. */
  thread?: string;
  answer?: PushAnswer;
  /** The number on the app's icon from now on (#345); left out, it stays as it is. */
  badge?: number;
}

/** One push as Apple takes it: what kind, how long it keeps trying, and what is in it. */
interface Push {
  type: "alert" | "background";
  /** 10 at once; 5 when it suits the phone, all Apple takes for one nobody sees. */
  priority: "10" | "5";
  keepS: number;
  body: Record<string, unknown>;
}

/** One a person sees. */
const shown = (message: PushMessage): Push => ({
  type: "alert",
  priority: "10",
  keepS: KEEP_TRYING_S,
  body: {
    aps: {
      alert: { title: message.title, body: message.body },
      sound: "default",
      ...(message.thread ? { "thread-id": message.thread } : {}),
      ...(message.answer ? { category: message.answer.kind } : {}),
      // With a number the app is woken too, so its widget follows (#345).
      ...(message.badge === undefined
        ? {}
        : { badge: message.badge, "content-available": 1 as const }),
    },
    ...(message.answer ? { answer: message.answer } : {}),
    ...(message.url ? { url: message.url } : {}),
  },
});

/** One nobody sees: iOS wakes the app, which sends the phone's calendars (#309). */
const WAKE: Push = {
  type: "background",
  priority: "5",
  keepS: WAKE_FOR_S,
  body: { aps: { "content-available": 1 }, wake: "calendars" },
};

/** How long Apple gets to answer one push (#322). */
const TIMEOUT_MS = 10_000;

/** What Apple made of one push. */
type Outcome =
  | { result: "sent" }
  | { result: "gone" }
  | { result: "wrong-server"; reason: "BadDeviceToken" | "BadEnvironmentKeyInToken" }
  | { result: "failed"; reason: string };

async function sendTo(
  environment: ApnsEnvironment,
  deviceToken: string,
  push: Push,
  key: ApnsKey,
): Promise<Outcome> {
  // Outside the try: a key we can't use is ours to hear about.
  const token = await providerToken(key);
  let res: Response;
  try {
    res = await fetch(`${HOSTS[environment]}/3/device/${deviceToken}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${token}`,
        "apns-topic": APPLE_CLIENT_ID,
        "apns-push-type": push.type,
        "apns-priority": push.priority,
        "apns-expiration": String(Math.floor(Date.now() / 1000) + push.keepS),
        "content-type": "application/json",
      },
      body: JSON.stringify(push.body),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
  } catch (err) {
    // This phone's push only: the next one's still goes out.
    return { result: "failed", reason: err instanceof Error ? err.name : "no answer" };
  }
  if (res.ok) return { result: "sent" };
  let reason = `HTTP ${res.status}`;
  try {
    const body = await res.json();
    if (typeof body?.reason === "string") reason = body.reason;
  } catch {
    // No JSON: the status says enough.
  }
  // The app is gone from the phone, or the token was replaced.
  if (res.status === 410 || reason === "Unregistered") return { result: "gone" };
  // The token, or the key (made for one server only), belongs to the other server.
  if (reason === "BadDeviceToken" || reason === "BadEnvironmentKeyInToken") {
    return { result: "wrong-server", reason };
  }
  if (reason === "ExpiredProviderToken" || reason === "InvalidProviderToken") {
    forgetProviderToken();
  }
  return { result: "failed", reason };
}

/**
 * Send one notification to one phone. `environment` is where its token last
 * worked, if known. Answers what happened, and which server took the token.
 */
export function deliver(
  deviceToken: string,
  environment: ApnsEnvironment | null,
  message: PushMessage,
  key: ApnsKey,
): Promise<Delivery> {
  return deliverPush(deviceToken, environment, shown(message), key);
}

/** Wake one phone, showing nothing. Sent means Apple took it, not that the phone woke. */
export function deliverWake(
  deviceToken: string,
  environment: ApnsEnvironment | null,
  key: ApnsKey,
): Promise<Delivery> {
  return deliverPush(deviceToken, environment, WAKE, key);
}

export type Delivery =
  | { result: "sent"; environment: ApnsEnvironment }
  | { result: "gone" }
  | { result: "failed"; reason: string };

async function deliverPush(
  deviceToken: string,
  environment: ApnsEnvironment | null,
  push: Push,
  key: ApnsKey,
): Promise<Delivery> {
  const first = environment ?? "production";
  const order: ApnsEnvironment[] = [first, first === "production" ? "sandbox" : "production"];
  let keyRefused: ApnsEnvironment | null = null;
  for (const server of order) {
    const outcome = await sendTo(server, deviceToken, push, key);
    if (outcome.result === "sent") return { result: "sent", environment: server };
    if (outcome.result === "wrong-server") {
      if (outcome.reason === "BadEnvironmentKeyInToken") keyRefused = server;
      continue;
    }
    return outcome;
  }
  // A server refused the key: the phone may be fine, so it is kept.
  if (keyRefused) {
    console.error(
      `APNs: the key ${key.keyId} is not made for ${keyRefused}; make one for Sandbox & Production`,
    );
    return { result: "failed", reason: `BadEnvironmentKeyInToken (${keyRefused})` };
  }
  // Neither server knows the token: as good as gone.
  return { result: "gone" };
}
