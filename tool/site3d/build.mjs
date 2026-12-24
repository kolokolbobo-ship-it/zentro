// Builds the 3D part of the site:  npm install && npm run build   (in this folder)
// The scenes and Zetti share one copy of three.js.
import { build } from 'esbuild';
import subsetFont from 'subset-font';
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';

const here = dirname(fileURLToPath(import.meta.url)), root = resolve(here, '../..'), site = resolve(root, 'website/assets');
rmSync(`${site}/3d`, { recursive: true, force: true });
await build({
  entryPoints: [`${here}/src/zetti-stage.js`, `${here}/src/scenes.js`], outdir: `${site}/3d`, splitting: true, chunkNames: 'three-[hash]',
  bundle: true, minify: true, format: 'esm', target: 'es2022', legalComments: 'none', logLevel: 'info',
});
cpSync(`${here}/node_modules/three/LICENSE`, `${site}/3d/three-LICENSE.txt`);

// The app's own Zetti, with the current mark on his hat.
const model = readFileSync(`${root}/assets/zetti3d/zetti.glb`);
writeFileSync(`${site}/zetti/zetti.glb`, model);
writeFileSync(`${site}/zetti/zetti.glb.gz`, gzipSync(model, { level: 9 }));

// The app's fonts, with only the letters of the two languages of the site.
let letters = '';
for (const [from, to] of [[0x20, 0x7e], [0xa0, 0xff], [0x400, 0x45f], [0x2010, 0x2027]]) for (let c = from; c <= to; c++) letters += String.fromCharCode(c);
letters += '…₽№−×→';
mkdirSync(`${site}/fonts`, { recursive: true });
for (const name of ['Display', 'Text']) {
  const font = await subsetFont(readFileSync(`${root}/assets/fonts/WixMadefor${name}-Variable.ttf`), letters, { targetFormat: 'woff2' });
  writeFileSync(`${site}/fonts/WixMadefor${name}.woff2`, font);
  console.log(name, font.length);
}
cpSync(`${root}/licenses/WixMadefor-OFL.txt`, `${site}/fonts/OFL.txt`);
