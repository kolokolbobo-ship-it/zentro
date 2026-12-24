// The night over the city, for the opening banner:  node scene.mjs
import { Resvg } from '@resvg/resvg-js';
import { execFileSync } from 'node:child_process';
import { rmSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { BOTTOM, TOP, svgPath } from './generate.mjs';

const out = resolve(dirname(fileURLToPath(import.meta.url)), '../../assets/branding/night');
let seed = 7;
const next = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const NIGHT = '#05010D';
const stars = Array.from({ length: 90 }, () =>
  `<circle cx="${(next() * 1200) | 0}" cy="${(next() * 230) | 0}" r="${(0.6 + next() * 1.3).toFixed(1)}" opacity="${(0.35 + next() * 0.65).toFixed(2)}"/>`).join('');
const town = Array.from({ length: 64 }, (_, i) => {
  const h = (12 + next() * next() * 74) | 0;
  const x = i * 19 - 4;
  const windows = Array.from({ length: (h / 9) | 0 }, (_, j) => next() > 0.45
    ? `<path fill="#D9C8FF" d="M${x + 3 + (next() > 0.5 ? 7 : 0)} ${322 - h + j * 9}h4v3h-4z"/>` : '').join('');
  return `<path fill="#1A0A40" d="M${x} ${318 - h}h17v${h + 20}h-17z"/>${windows}`;
}).join('');
const fir = (x, y, h) => `<path fill="${NIGHT}" d="M${x} ${y - h}l${h * 0.14} ${h * 0.3}h${-h * 0.05}l${h * 0.13} ${h * 0.28}h${-h * 0.06}l${h * 0.15} ${h * 0.42}h${-h * 0.62}l${h * 0.15} ${-h * 0.42}h${-h * 0.06}l${h * 0.13} ${-h * 0.28}h${-h * 0.05}z"/>`;
const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 348"><defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#0B0320"/><stop offset=".5" stop-color="#34138A"/><stop offset=".86" stop-color="#8A5BFF"/><stop offset="1" stop-color="#C9AEFF"/></linearGradient>
<linearGradient id="fall" x1="1" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff"/></linearGradient>
<linearGradient id="dim"><stop stop-color="#0B0320"/><stop offset=".6" stop-color="#0B0320" stop-opacity="0"/></linearGradient></defs>
<path fill="url(#sky)" d="M0 0h1200v348H0z"/><g fill="#fff">${stars}</g><path fill="url(#fall)" d="m842 32-148 92 1.500 2.500z"/>
<path fill="#5A2BD0" d="M0 306q150-60 300-24t250-12 240-26 230 14 180-18v108H0z"/><path fill="#3A1696" d="M0 312q160-24 350-10t350-2 500-20v68H0z"/>
${town}<path fill="#1A0A40" d="M0 316h1200v32H0z"/><path fill="url(#dim)" d="M0 0h1200v348H0z"/>
<path fill="${NIGHT}" d="M380 348q300-14 430-52 90-34 190-26 110 8 200-12v90z"/>${fir(1105, 284, 170)}${fir(1165, 282, 118)}${fir(842, 300, 62)}
<g transform="translate(962 276)"><path fill="none" stroke="${NIGHT}" stroke-width="17" stroke-linecap="round" stroke-linejoin="round" d="M-31-66-54-32-60 4M31-66 54-32 60 4"/><path fill="${NIGHT}" d="M-10-96h20l2 14q24 3 28 20l-6 40q14 12 12 32h-92q-2-20 12-32l-6-40q4-17 28-20z"/><circle cx="0" cy="-112" r="27" fill="${NIGHT}"/>
<path fill="none" stroke="#B79BFF" stroke-width="5" d="M-28-108a28 29 0 0 1 56 0"/><rect x="-35" y="-117" width="12" height="24" rx="6" fill="#B79BFF"/><rect x="23" y="-117" width="12" height="24" rx="6" fill="#B79BFF"/>
<path fill="none" stroke="#8A5BFF" stroke-width="2.500" stroke-linecap="round" d="M14-81q18 2 25 11L61-35 68 0"/>
<g transform="translate(-12 -58) scale(.24)"><path fill="#C8B5FF" d="${svgPath(TOP)}"/><path fill="#7B4DFF" d="${svgPath(BOTTOM)}"/></g></g></svg>`;
writeFileSync(`${out}.png`, new Resvg(svg, { fitTo: { mode: 'width', value: 2400 } }).render().asPng());
// A photograph's format: the sky is smooth and the file a fifth of the size.
execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', `${out}.png`, '-c:v', 'libwebp', '-quality', '90', `${out}.webp`]);
rmSync(`${out}.png`);
console.log('Night written');
