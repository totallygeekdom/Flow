// Draws Settings > Appearance > App Icon from Android's launcher icons, in the Mac's icon shape.
// Run again after Android's icons change (needs Node and Playwright):  node mac/scripts/app-icons.mjs
import { readFileSync, writeFileSync, mkdirSync, rmSync } from 'node:fs';
import { createRequire } from 'node:module';
const { chromium } = createRequire(import.meta.url)('playwright');

const root = new URL('../..', import.meta.url).pathname;
const res = root + 'app/src/main/res/';
const out = root + 'mac/FlowMac/Assets.xcassets/AppIcons/';
const read = (path) => readFileSync(res + path, 'utf8').replace(/<!--[\s\S]*?-->/g, '');
const colors = Object.fromEntries([...read('values/colors.xml')
  .matchAll(/<color name="(\w+)">(#\w+)<\/color>/g)].map((m) => [m[1], m[2]]));

const attrs = (tag) => Object.fromEntries([...tag.matchAll(/android:(\w+)="([^"]*)"/g)].map((m) => [m[1], m[2]]));
// Android writes #AARRGGBB.
const paint = (value) => {
  if (!value || value.endsWith('transparent')) return ['none', 1];
  if (value.length === 9) return ['#' + value.slice(3), parseInt(value.slice(1, 3), 16) / 255];
  return [value, 1];
};

function shapes(drawable) {
  const xml = read(`drawable/${drawable}.xml`);
  const vector = attrs(xml.match(/<vector[\s\S]*?>/)[0]);
  let svg = `<g transform="scale(${108 / vector.viewportWidth} ${108 / vector.viewportHeight})">`;
  for (const [tag, closing, name] of xml.matchAll(/<(\/?)(group|path)\b[\s\S]*?>/g)) {
    const a = attrs(tag);
    if (name === 'group') {
      if (closing) { svg += '</g>'; continue; }
      const px = +(a.pivotX ?? 0), py = +(a.pivotY ?? 0);
      svg += `<g transform="translate(${+(a.translateX ?? 0) + px} ${+(a.translateY ?? 0) + py}) ` +
        `rotate(${a.rotation ?? 0}) scale(${a.scaleX ?? 1} ${a.scaleY ?? 1}) translate(${-px} ${-py})">`;
    } else {
      const [fill, fillOpacity] = paint(a.fillColor);
      const [stroke, strokeOpacity] = paint(a.strokeColor);
      svg += `<path d="${a.pathData}" fill="${fill}" fill-opacity="${fillOpacity}" fill-rule="${(a.fillType ?? 'nonZero').toLowerCase()}" ` +
        `stroke="${stroke}" stroke-opacity="${strokeOpacity}" stroke-width="${a.strokeWidth ?? 0}" ` +
        `stroke-linecap="${a.strokeLineCap ?? 'butt'}" stroke-linejoin="${a.strokeLineJoin ?? 'miter'}"/>`;
    }
  }
  return svg + '</g>';
}

// The same aliases, in the same order, as util/AppIcons.kt.
const kotlin = readFileSync(root + 'app/src/main/java/io/github/aedev/flow/util/AppIcons.kt', 'utf8');
const icons = [...kotlin.matchAll(/LauncherIcon\("\.(\w+)", R\.string\.\w+, R\.mipmap\.(\w+)\)/g)];

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 512, height: 512 } });
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
const info = { author: 'xcode', version: 1 };
writeFileSync(out + 'Contents.json', JSON.stringify({ info }, null, 2) + '\n');
for (const [, suffix, mipmap] of icons) {
  const adaptive = read(`mipmap-anydpi-v26/${mipmap}.xml`);
  const background = colors[adaptive.match(/<background android:drawable="@color\/(\w+)"/)[1]];
  const foreground = adaptive.match(/<foreground android:drawable="@drawable\/(\w+)"/)[1];
  // Apple's grid: an 824pt rounded square inside 1024. It holds the middle 72 of Android's 108,
  // which is the part a launcher shows.
  await page.setContent(`<style>body{margin:0}</style>
    <svg width="512" height="512" viewBox="0 0 1024 1024">
      <rect x="100" y="100" width="824" height="824" rx="185" fill="${background}"/>
      <svg x="100" y="100" width="824" height="824" viewBox="18 18 72 72">${shapes(foreground)}</svg>
    </svg>`);
  const set = `${out}${suffix}.imageset/`;
  mkdirSync(set);
  await page.screenshot({ path: set + 'icon.png', omitBackground: true });
  writeFileSync(set + 'Contents.json',
    JSON.stringify({ images: [{ idiom: 'universal', filename: 'icon.png' }], info }, null, 2) + '\n');
}
await browser.close();
console.log(`${icons.length} icons`);
