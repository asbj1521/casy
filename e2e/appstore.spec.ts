/**
 * The App Store's screenshots (#271, #202), made rather than tested: only
 * through `npm run appstore:shots` (scripts/native/appstore-shots.sh), which
 * first takes the iPhone app's own screens on a simulator (AppStoreUITests)
 * over the test backend's made-up groups. Each is set here on a slide with a
 * line above it, in Danish and English, at the size App Store Connect asks for
 * (6.3 inch, 402 x 874 points, 1206 x 2622 pixels). One idea a slide, told
 * about the same Friday, with the piece it is about lifted out of the screen;
 * the last is only the name. Written to the screenshots folder beside the code
 * ("Casy App Store screenshots light", kept out of git), as "2.0.0 Dansk" and
 * "2.0.0 English".
 */
import { mkdirSync, readFileSync, rmSync } from "node:fs";
import { createRequire } from "node:module";

import { expect, test } from "./fixtures";

test.skip(!process.env.APPSTORE_SHOTS, "made on demand: npm run appstore:shots");

test.use({ viewport: { width: 402, height: 874 }, deviceScaleFactor: 3 });

const OUT = "Casy App Store screenshots light";
const FOLDER = { da: "2.0.0 Dansk", en: "2.0.0 English" } as const;
const RAW = process.env.APPSTORE_RAW ?? "";

/** A piece of the screen, in its own points, lifted out and shown `scale` times the phone's size. */
interface Lift {
  x: number;
  y: number;
  w: number;
  h: number;
  radius: number;
  scale: number;
}

interface Slide {
  name: string;
  da: string;
  en: string;
  lift?: Lift;
  confetti?: boolean;
  /** How big the phone stands on the slide, when not as on the others. */
  size?: number;
}

/** The slides, in order: the app's screen and the line over it. */
const SLIDES: Slide[] = [
  {
    name: "day",
    da: "Find dagen, hvor alle kan",
    en: "Find the day everyone can",
    lift: { x: 50, y: 557, w: 346, h: 181, radius: 10, scale: 1.16 },
  },
  { name: "month", da: "Grønt betyder, at alle kan", en: "Green means everyone can" },
  { name: "vote", da: "Swipe ja, hvis du kan", en: "Swipe yes if you can", size: 0.82 },
  {
    name: "landed",
    da: "Så er dagen fundet",
    en: "And the day is found",
    lift: { x: 228.5, y: 422, w: 60, h: 64, radius: 10, scale: 2.5 },
    confetti: true,
  },
  {
    name: "rules",
    da: "Aldrig før 10? Bare sig det",
    en: "Never before 10?\nJust say so",
    lift: { x: 16, y: 208, w: 370, h: 119, radius: 16, scale: 1.12 },
  },
];

function taken(lang: string, name: string) {
  return `${RAW}/${lang}-${name}.png`;
}

test.describe.serial("slides", () => {
  for (const lang of ["da", "en"] as const) {
    test(`${lang}`, async ({ page }) => {
      const out = `${OUT}/${FOLDER[lang]}`;
      rmSync(out, { recursive: true, force: true });
      mkdirSync(out, { recursive: true });
      let n = 1;
      for (const { name, lift, confetti, size, ...line } of SLIDES) {
        const shot = `data:image/png;base64,${readFileSync(taken(lang, name)).toString("base64")}`;
        await page.setContent(
          slide(
            `${confetti ? CONFETTI : ""}<p class="line">${line[lang]}</p>${iphone(shot, size)}${lift ? lifted(shot, lift) : ""}`,
          ),
        );
        await expect(page.locator(".screen img")).toHaveJSProperty("complete", true);
        await page.screenshot({ path: `${out}/${n++}-${name}.png` });
      }
      // Only the name, in the listing's language: the Danish letters as drawn, the English
      // ones as the site's LogoMark sets them (Anton, stretched upward as the Danish).
      const logo =
        lang === "da" ? readFileSync("docs/brand/icon-letters.svg", "utf8") : ENGLISH_MARK;
      await page.setContent(slide(`<div class="name">${logo}</div>`));
      await page.evaluate(() => document.fonts.ready);
      await page.screenshot({ path: `${out}/${n}-name.png` });
    });
  }
});

/** The screen's own size in points (iPhone 17), how big it stands on the slide, and how far down. */
const SCREEN = { w: 402, h: 874, radius: 55 };
const K = 0.88;
const TOP = 184;
const BEZEL = 13;
const BAND = 4.5;

/**
 * An iPhone drawn around the screen: titanium band, black border, the
 * Dynamic Island, all in the screen's own points and scaled down together.
 * It runs off the slide's bottom edge. The status bar is the simulator's own.
 */
function iphone(shot: string, size = K) {
  const edge = BEZEL + BAND;
  const outerW = (SCREEN.w + 2 * edge) * size;
  const outerH = (SCREEN.h + 2 * edge) * size;
  return `<div class="device" style="width:${outerW}px;height:${outerH}px;border-radius:${(SCREEN.radius + edge) * size}px">
    <div class="glass" style="inset:${BAND * size}px;border-radius:${(SCREEN.radius + BEZEL) * size}px">
      <div class="screen" style="left:${BEZEL * size}px;top:${BEZEL * size}px;width:${SCREEN.w}px;height:${SCREEN.h}px;transform:scale(${size});border-radius:${SCREEN.radius}px">
        <img src="${shot}" width="${SCREEN.w}" height="${SCREEN.h}">
        <div class="island"></div>
      </div>
    </div>
  </div>`;
}

/** The lifted piece, grown from where it is on the phone, and kept on the slide. */
function lifted(shot: string, { x, y, w, h, radius, scale }: Lift) {
  const k = K * scale;
  const left = (SCREEN.w - SCREEN.w * K) / 2 + (x + w / 2) * K - (w * k) / 2;
  const top = TOP + (BEZEL + BAND) * K + (y + h / 2) * K - (h * k) / 2;
  const at = Math.min(Math.max(left, 14), SCREEN.w - 14 - w * k);
  return `<div class="lift" style="left:${at}px;top:${Math.min(top, SCREEN.h - 16 - h * k)}px;width:${w * k}px;height:${h * k}px;border-radius:${radius * k}px">
    <img src="${shot}" style="width:${SCREEN.w * k}px;left:${-x * k}px;top:${-y * k}px">
  </div>`;
}

/** Confetti around the line, above the phone and never over its calendar: where each piece is. */
const CONFETTI = [
  [22, 38],
  [70, 20],
  [118, 34],
  [176, 14],
  [238, 30],
  [292, 16],
  [338, 40],
  [376, 22],
  [14, 92],
  [42, 128],
  [380, 80],
  [368, 126],
  [20, 166],
  [84, 160],
  [146, 166],
  [214, 158],
  [276, 167],
  [328, 160],
  [382, 160],
]
  .map(([x, y], i) => {
    const colour = ["#ffd60a", "#fff", "#34d399", "#38bdf8"][i % 4];
    return `<i style="left:${x}px;top:${y}px;width:${7 + (i % 3) * 2}px;height:${12 + (i % 4) * 2}px;background:${colour};transform:rotate(${(i * 53) % 180}deg)"></i>`;
  })
  .join("");

/** "WE'LL" over "FIND A DAY", as LogoMark's English mark draws it. */
const ENGLISH_MARK = (() => {
  const line = (text: string, width: number, tall: number, top: number) => {
    const sx = 800 / width;
    const sy = sx * tall;
    return `<text transform="translate(0 ${top + 87 * sy}) scale(${sx} ${sy})" textLength="${width}" lengthAdjust="spacing" style="font-family: Anton; font-size: 100px">${text}</text>`;
  };
  return `<svg viewBox="0 0 800 876" fill="#fff" style="width: 62%">${line("WE\u2019LL", 215, 1.5, 0)}${line("FIND A DAY", 397, 2, 529)}</svg>`;
})();

/** Anton, for the English name's letters, from the package the site serves it from. */
const ANTON = readFileSync(
  createRequire(import.meta.url).resolve("@fontsource/anton/files/anton-latin-400-normal.woff2"),
).toString("base64");

function slide(body: string) {
  return `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><style>
    @font-face { font-family: Anton; src: url(data:font/woff2;base64,${ANTON}) format("woff2"); }
    html, body { margin: 0; width: 402px; height: 874px; overflow: hidden; }
    body { position: relative; background: #FF4D00; font-family: -apple-system, system-ui, sans-serif; }
    .b { position: absolute; border-radius: 50%; }
    .name { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; }
    .name svg { width: 78%; height: auto; }
    .name svg path, .name svg * { fill: #fff; }
    .line { position: absolute; left: 20px; right: 20px; top: 54px; margin: 0; color: #fff;
      font-size: 45px; line-height: 1.02; font-weight: 800; text-align: center; letter-spacing: -0.025em; text-wrap: balance; white-space: pre-line; }
    .device { position: absolute; left: 50%; top: ${TOP}px; transform: translateX(-50%);
      background: linear-gradient(90deg, #8c8f94 0%, #e6e7e9 6%, #b9bcc0 20%, #d9dadc 50%, #b9bcc0 80%, #e6e7e9 94%, #8c8f94 100%);
      box-shadow: 0 34px 70px rgb(0 0 0 / 0.32), 0 8px 18px rgb(0 0 0 / 0.18); }
    .glass { position: absolute; background: #0b0b0c; }
    .screen { position: absolute; transform-origin: 0 0; overflow: hidden; background: #fff; }
    .screen img { display: block; }
    .lift { position: absolute; overflow: hidden; background: #fff;
      box-shadow: 0 22px 44px rgb(0 0 0 / 0.34), 0 4px 12px rgb(0 0 0 / 0.2); }
    .lift img { position: absolute; display: block; }
    i { position: absolute; border-radius: 2px; }
    .island { position: absolute; left: 50%; top: 14px; width: 126px; height: 37px; margin-left: -63px;
      border-radius: 19px; background: #000; }
  </style></head><body>
    <div class="b" style="width:620px;height:620px;left:-260px;top:520px;background:radial-gradient(circle at 30% 25%, #fde68a, #ffd60a 50%, #fbbf24)"></div>
    <div class="b" style="width:560px;height:560px;left:180px;top:-200px;background:radial-gradient(circle at 30% 25%, #fb7185, #ff2d78 50%, #e11d48)"></div>
    <div class="b" style="width:520px;height:520px;left:160px;top:640px;background:radial-gradient(circle at 30% 25%, #fdba74, #fb923c 45%, #f43f5e)"></div>
    ${body}
  </body></html>`;
}
