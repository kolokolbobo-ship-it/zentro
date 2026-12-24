// Draws the whole Zentro identity from one description of its geometry:
//   npm ci && npm run generate                 (in this folder)
//   npm run generate -- --website              also the pictures of the site
//
// The mark is a Z made of two equal halves, one turned by half a circle: one
// stream hands over to the next. The name beside it is set in Wix Madefor
// Display and stored as outlines, so nothing here needs the font at run time.
import * as fontkit from 'fontkit';
import { Resvg } from '@resvg/resvg-js';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');

export const COLORS = {
  violet: '#7B4DFF', // on black
  deep: '#6536EB', // on white
  tile: '#6A3BF5', // behind the app icon
  black: '#000000',
  snow: '#F7F4FF',
};

// ---- geometry ----

/** A closed shape as commands. Points are [x, y, corner radius]. */
function shape(points) {
  const n = points.length;
  const out = [];
  points.forEach(([x, y, r = 0], i) => {
    const op = i === 0 ? 'M' : 'L';
    if (!r) return out.push([op, x, y]);
    const [px, py] = points[(i + n - 1) % n];
    const [qx, qy] = points[(i + 1) % n];
    const a = [px - x, py - y];
    const b = [qx - x, qy - y];
    const la = Math.hypot(...a);
    const lb = Math.hypot(...b);
    const half = Math.acos((a[0] * b[0] + a[1] * b[1]) / (la * lb)) / 2;
    const cut = Math.min(r / Math.tan(half), la / 2, lb / 2);
    const radius = cut * Math.tan(half);
    out.push([op, x + (a[0] / la) * cut, y + (a[1] / la) * cut]);
    out.push(['A', radius, x + (b[0] / lb) * cut, y + (b[1] / lb) * cut, a[0] * b[1] - a[1] * b[0] < 0 ? 1 : 0]);
  });
  out.push(['Z']);
  return out;
}

const round = (v) => +v.toFixed(2);
export const svgPath = (commands) => commands.map(([op, ...v]) => {
  if (op === 'A') return `A${round(v[0])} ${round(v[0])} 0 0 ${v[3]} ${round(v[1])} ${round(v[2])}`;
  return op + v.map(round).join(' ');
}).join('');

/** The upper half. Its long edge and the inner one run parallel. */
export const TOP = shape([[0, 0, 4], [100, 0, 1.6], [0, 91.2, 3], [0, 66.5, 2.5], [43.2, 27.1, 0], [0, 27.1, 4]]);
/** The same half, turned by 180 degrees about the middle of the square. */
export const BOTTOM = TOP.map(([op, ...v]) => {
  if (op === 'A') return [op, v[0], 100 - v[1], 100 - v[2], v[3]];
  return op === 'Z' ? [op] : [op, 100 - v[0], 100 - v[1]];
});

// The play button over a picture, in a box of 90 by 100.
const PLAY = shape([[0, 0, 7], [0, 100, 7], [90, 50, 7]]);

// The name: capitals are 100 high and stand on y = 100.
const font = (await fontkit.open(resolve(root, 'assets/fonts/WixMadeforDisplay-Variable.ttf'))).getVariation({ wght: 800 });
const unit = 100 / font.capHeight;
const run = font.layout('Zentro');
const OPS = { moveTo: 'M', lineTo: 'L', quadraticCurveTo: 'Q', bezierCurveTo: 'C', closePath: 'Z' };
let pen = 0;
const WORD = run.glyphs.flatMap((glyph, i) => {
  const x = pen;
  pen += run.positions[i].xAdvance - 0.035 * font.unitsPerEm;
  return glyph.path.commands.map(({ command, args }) => [
    OPS[command],
    ...args.map((v, k) => (k % 2 ? 100 - v * unit : (v + x) * unit)),
  ]);
});
const WORD_WIDTH = pen * unit;

// ---- artwork ----

const svg = (w, h, body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${round(w)} ${round(h)}">${body}</svg>\n`;
const at = (commands, x, y, scale, color) =>
  `<path fill="${color}" transform="translate(${round(x)} ${round(y)}) scale(${+scale.toFixed(4)})" d="${svgPath(commands)}"/>`;
/** The mark at [x], [y], [side] wide. */
const markAt = (x, y, side, top, bottom) => at(TOP, x, y, side / 100, top) + at(BOTTOM, x, y, side / 100, bottom);

const symbol = (top, bottom = top) => svg(100, 100, markAt(0, 0, 100, top, bottom));
const LOGO = { mark: 190, gap: 56 };
const logo = (ink, accent = ink) => svg(LOGO.mark + LOGO.gap + WORD_WIDTH, LOGO.mark,
  markAt(0, 0, LOGO.mark, ink, accent) + at(WORD, LOGO.mark + LOGO.gap, (LOGO.mark - 100) / 2, 1, ink));
const stacked = (ink, accent) => svg(WORD_WIDTH, 420,
  markAt((WORD_WIDTH - 250) / 2, 0, 250, ink, accent) + at(WORD, 0, 316, 1, ink));
/** [size] is the share of the 1024 square that the mark takes. */
const centred = (top, bottom, size, background = '') => {
  const side = 1024 * size;
  return svg(1024, 1024, background + markAt((1024 - side) / 2, (1024 - side) / 2, side, top, bottom));
};
const tile = (fill, top, bottom, line = '') =>
  centred(top, bottom, 0.52, `<rect width="1024" height="1024" rx="230" fill="${fill}"${line}/>`);
const { violet, deep, black, snow } = COLORS;
const appIcon = tile(COLORS.tile, '#FFFFFF', black);
// Small icons need a larger mark and less rounding to stay readable.
const smallIcon = centred('#FFFFFF', black, 0.66, `<rect width="1024" height="1024" rx="190" fill="${COLORS.tile}"/>`);

const png = (source, width) => new Resvg(source, { fitTo: { mode: 'width', value: width } }).render().asPng();
const save = (path, data) => {
  const file = resolve(root, path);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, data);
};

const B = 'assets/branding';
const vectors = {
  'zentro-symbol-dark': [symbol(black, deep), 1024],
  'zentro-symbol-white': [symbol(snow, violet), 1024],
  'zentro-symbol-violet': [symbol(COLORS.tile), 1024],
  'zentro-symbol-mono': [symbol('currentColor')],
  'zentro-logo-dark': [logo(snow, violet), 2048],
  'zentro-logo-light': [logo(black, deep), 2048],
  'zentro-logo-mono': [logo('currentColor')],
  'zentro-logo-stacked-dark': [stacked(snow, violet), 1600],
  'zentro-appicon': [appIcon, 1024, 256],
  'zentro-appicon-light': [tile('#FFFFFF', black, deep, ' stroke="#D9CEF5" stroke-width="6"'), 1024],
  'zentro-adaptive-foreground': [centred('#FFFFFF', black, 0.5), 1024],
  'zentro-adaptive-monochrome': [centred('#FFFFFF', '#FFFFFF', 0.5), 1024],
};
for (const [name, [source, ...sizes]] of Object.entries(vectors)) {
  save(`${B}/${name}.svg`, source);
  for (const size of sizes) save(`${B}/${name}-${size}.png`, png(source, size));
}

// Windows: every size drawn on its own instead of shrunk from 256.
const sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256];
const images = sizes.map((s) => png(s < 64 ? smallIcon : appIcon, s));
const head = Buffer.alloc(6 + 16 * sizes.length);
head.writeUInt16LE(1, 2);
head.writeUInt16LE(sizes.length, 4);
let offset = head.length;
sizes.forEach((s, i) => {
  const at = 6 + 16 * i;
  head.writeUInt8(s % 256, at);
  head.writeUInt8(s % 256, at + 1);
  head.writeUInt16LE(1, at + 4);
  head.writeUInt16LE(32, at + 6);
  head.writeUInt32LE(images[i].length, at + 8);
  head.writeUInt32LE(offset, at + 12);
  offset += images[i].length;
});
save('windows/runner/resources/app_icon.ico', Buffer.concat([head, ...images]));

// Android. The launcher insets the adaptive layers by 16% (launcher_icon.xml).
const res = 'android/app/src/main/res';
for (const [density, scale] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
  save(`${res}/mipmap-${density}/launcher_icon.png`, png(appIcon, 48 * scale));
  save(`${res}/mipmap-${density}/ic_launcher.png`, png(appIcon, 48 * scale));
  save(`${res}/drawable-${density}/ic_launcher_foreground.png`, png(vectors['zentro-adaptive-foreground'][0], 108 * scale));
  save(`${res}/drawable-${density}/ic_launcher_monochrome.png`, png(vectors['zentro-adaptive-monochrome'][0], 108 * scale));
}
// Android 12 shows the middle two thirds of the splash picture.
save(`${res}/drawable/zentro_splash.png`, png(centred(snow, violet, 0.44), 864));

if (process.argv.includes('--website')) {
  save('website/assets/appicon-256.png', png(appIcon, 256));
  save('website/assets/logo-symbol.png', png(symbol(snow, violet), 256));
  save('website/assets/logo-dark.png', png(logo(snow, violet), 1024));
}

// The app draws the same outlines itself.
const dart = (name, commands) => `Path ${name}() => Path()
${commands.map(([op, ...v]) => {
    if (op === 'M') return `  ..moveTo(${v.map(round).join(', ')})`;
    if (op === 'L') return `  ..lineTo(${v.map(round).join(', ')})`;
    if (op === 'Q') return `  ..quadraticBezierTo(${v.map(round).join(', ')})`;
    if (op === 'C') return `  ..cubicTo(${v.map(round).join(', ')})`;
    if (op === 'A') return `  ..arcToPoint(const Offset(${round(v[1])}, ${round(v[2])}), radius: const Radius.circular(${round(v[0])}), clockwise: ${v[3] === 1})`;
    return '  ..close()';
  }).join('\n')};
`;
save('lib/design/logo_paths.dart', `// Written by tool/brand/generate.mjs. Do not edit by hand.
import 'dart:ui';

/// The upper half of the mark, in a square of 100.
${dart('zentroMarkTopPath', TOP)}
/// The lower half, in the same square.
${dart('zentroMarkBottomPath', BOTTOM)}
/// The name: capitals 100 high, and [zentroWordWidth] wide.
${dart('zentroWordPath', WORD)}
/// The play button, 90 wide and 100 high.
${dart('zentroPlayPath', PLAY)}
const double zentroWordWidth = ${round(WORD_WIDTH)};
`);

// One page with everything on it.
const inner = (source) => source.replace(/^<svg[^>]*>|<\/svg>\s*$/g, '');
const place = (source, x, y, scale) => `<g transform="translate(${x} ${y}) scale(${scale})">${inner(source)}</g>`;
const swatch = (x, color) => `<rect x="${x}" y="1010" width="400" height="120" fill="${color}"/>`;
const sheet = svg(1600, 1130, `<rect width="1600" height="1130" fill="${black}"/>
<rect x="800" width="800" height="505" fill="${COLORS.tile}"/><rect x="800" y="505" width="800" height="505" fill="${snow}"/>
${place(logo(snow, violet), 110, 165, 0.92)}
${place(symbol('#FFFFFF', black), 1070, 122, 2.6)}
${place(logo(black, deep), 910, 670, 0.92)}
${place(appIcon, 110, 640, 0.24)}${place(smallIcon, 420, 822, 0.0625)}${place(smallIcon, 510, 854, 0.03125)}${place(smallIcon, 566, 870, 0.015625)}
${swatch(0, violet)}${swatch(400, deep)}${swatch(800, black)}${swatch(1200, '#C8B5FF')}`);
save(`${B}/identity-preview.png`, png(sheet, 1600));
console.log('Zentro identity written');
