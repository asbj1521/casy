/**
 * The App Store's screenshots (#271, #202), made rather than tested: only
 * through `npm run appstore:shots` (scripts/native/appstore-shots.sh), which
 * first takes the iPhone app's own screens on a simulator (AppStoreUITests)
 * over the test backend's made-up groups. Each is set here on a slide with a
 * line above it, in Danish and English, at the size App Store Connect asks for
 * (6.3 inch, 402 x 874 points, 1206 x 2622 pixels). The first slide is only
 * the name. Written to the screenshots folder beside the code ("Casy App Store
 * screenshots light", kept out of git), as "2.0.0 Dansk" and "2.0.0 English".
 */
import { mkdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";

import { expect, test } from "./fixtures";

test.skip(!process.env.APPSTORE_SHOTS, "made on demand: npm run appstore:shots");

test.use({ viewport: { width: 402, height: 874 }, deviceScaleFactor: 3 });

const OUT = "Casy App Store screenshots light";
const FOLDER = { da: "2.0.0 Dansk", en: "2.0.0 English" } as const;
const RAW = process.env.APPSTORE_RAW ?? "";

/** The slides after the name, in order: the app's screen and the line over it. */
const SLIDES = [
  { name: "together", da: "Grønt, når alle kan", en: "Green when everyone can" },
  { name: "dates", da: "Vi finder de bedste datoer", en: "We find the best dates" },
  { name: "vote", da: "Stem med et swipe", en: "Vote with a swipe" },
  { name: "agreed", da: "Og så er dagen fundet", en: "And the day is found" },
  { name: "rules", da: "Sig dine regler, så husker vi dem", en: "Say your rules and we remember" },
] as const;

/** The slides: the bubbles, a line, and the screen in a real iPhone, island and status bar. */
test.describe.serial("slides", () => {
  for (const lang of ["da", "en"] as const) {
    test(`${lang}`, async ({ page }) => {
      mkdirSync(`${OUT}/${FOLDER[lang]}`, { recursive: true });
      // The name in the listing's language: the Danish letters as drawn, the English
      // ones as the site's LogoMark sets them (Anton, stretched upward as the Danish).
      const logo =
        lang === "da" ? readFileSync("docs/brand/icon-letters.svg", "utf8") : ENGLISH_MARK;
      // 1: only the name.
      await page.setContent(slide(`<div class="name">${logo}</div>`));
      await page.evaluate(() => document.fonts.ready);
      await page.screenshot({ path: `${OUT}/${FOLDER[lang]}/1-name.png` });
      let n = 2;
      for (const { name, ...line } of SLIDES) {
        const shot = readFileSync(`${RAW}/${lang}-${name}.png`).toString("base64");
        await page.setContent(slide(`<p class="line">${line[lang]}</p>${iphone(shot)}`));
        await expect(page.locator(".screen img")).toHaveJSProperty("complete", true);
        await page.screenshot({ path: `${OUT}/${FOLDER[lang]}/${n++}-${name}.png` });
      }
    });
  }
});

/** The screen's own size in points (iPhone 17), and how big it stands on the slide. */
const SCREEN = { w: 402, h: 874, radius: 55 };
const K = 0.74;

/**
 * An iPhone drawn around the screen: titanium band, black border, the
 * Dynamic Island, all in the screen's own points and scaled down together.
 * The status bar is the simulator's own.
 */
function iphone(shot: string) {
  const bezel = 13;
  const band = 4.5;
  const outerW = (SCREEN.w + 2 * (bezel + band)) * K;
  const outerH = (SCREEN.h + 2 * (bezel + band)) * K;
  return `<div class="device" style="width:${outerW}px;height:${outerH}px;border-radius:${(SCREEN.radius + bezel + band) * K}px">
    <div class="glass" style="inset:${band * K}px;border-radius:${(SCREEN.radius + bezel) * K}px">
      <div class="screen" style="left:${bezel * K}px;top:${bezel * K}px;width:${SCREEN.w}px;height:${SCREEN.h}px;transform:scale(${K});border-radius:${SCREEN.radius}px">
        <img src="data:image/png;base64,${shot}" width="${SCREEN.w}" height="${SCREEN.h}">
        <div class="island"></div>
      </div>
    </div>
  </div>`;
}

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
    .line { position: absolute; left: 28px; right: 28px; top: 58px; margin: 0; color: #fff;
      font-size: 35px; line-height: 1.08; font-weight: 800; text-align: center; letter-spacing: -0.01em; text-wrap: balance; }
    .device { position: absolute; left: 50%; top: 172px; transform: translateX(-50%);
      background: linear-gradient(90deg, #8c8f94 0%, #e6e7e9 6%, #b9bcc0 20%, #d9dadc 50%, #b9bcc0 80%, #e6e7e9 94%, #8c8f94 100%);
      box-shadow: 0 34px 70px rgb(0 0 0 / 0.32), 0 8px 18px rgb(0 0 0 / 0.18); }
    .glass { position: absolute; background: #0b0b0c; }
    .screen { position: absolute; transform-origin: 0 0; overflow: hidden; background: #fff; }
    .screen img { display: block; }
    .island { position: absolute; left: 50%; top: 14px; width: 126px; height: 37px; margin-left: -63px;
      border-radius: 19px; background: #000; }
  </style></head><body>
    <div class="b" style="width:620px;height:620px;left:-260px;top:520px;background:radial-gradient(circle at 30% 25%, #fde68a, #ffd60a 50%, #fbbf24)"></div>
    <div class="b" style="width:560px;height:560px;left:180px;top:-200px;background:radial-gradient(circle at 30% 25%, #fb7185, #ff2d78 50%, #e11d48)"></div>
    <div class="b" style="width:520px;height:520px;left:160px;top:640px;background:radial-gradient(circle at 30% 25%, #fdba74, #fb923c 45%, #f43f5e)"></div>
    ${body}
  </body></html>`;
}
