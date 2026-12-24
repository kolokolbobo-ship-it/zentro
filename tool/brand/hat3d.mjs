// Puts the current mark on the hat of the 3D Zetti:  node hat3d.mjs
// The hat's first mark is one white part of the model. Both halves of the
// current one take its place, in the same plane. Starts from the model as it
// was first made, from git, so it can run again.
import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { BOTTOM, TOP } from './generate.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const file = 'assets/zetti3d/zetti.glb';
const glb = execFileSync('git', ['show', `de8377e:${file}`], { cwd: root, maxBuffer: 1 << 26 });
const jsonLength = glb.readUInt32LE(12);
const gltf = JSON.parse(glb.subarray(20, 20 + jsonLength));
const parts = [glb.subarray(28 + jsonLength, 28 + jsonLength + glb.readUInt32LE(20 + jsonLength))];
let size = parts[0].length;

/** The outline of a half as points; each round corner becomes a few. */
function outline(commands) {
  const points = [];
  for (const [op, ...v] of commands) {
    if (op === 'M' || op === 'L') points.push([v[0], v[1]]);
    if (op !== 'A') continue;
    const [r, x, y, sweep] = v;
    const [px, py] = points.at(-1);
    const [dx, dy] = [x - px, y - py];
    const chord = Math.hypot(dx, dy);
    const rise = Math.sqrt(Math.max(0, r * r - (chord * chord) / 4)) * (sweep ? 1 : -1);
    const [cx, cy] = [(px + x) / 2 - (dy / chord) * rise, (py + y) / 2 + (dx / chord) * rise];
    const from = Math.atan2(py - cy, px - cx);
    let turn = Math.atan2(y - cy, x - cx) - from;
    if (sweep && turn < 0) turn += 2 * Math.PI;
    if (!sweep && turn > 0) turn -= 2 * Math.PI;
    for (let i = 1; i <= 4; i++) points.push([cx + r * Math.cos(from + (turn * i) / 4), cy + r * Math.sin(from + (turn * i) / 4)]);
  }
  return points.filter((p, i) => {
    const q = points[(i + points.length - 1) % points.length];
    return Math.hypot(p[0] - q[0], p[1] - q[1]) > 0.01;
  });
}

/** Ear clipping: a simple outline into triangles. */
function triangles(points) {
  const cross = (a, b, c) => (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
  const area = points.reduce((sum, p, i) => sum + p[0] * points[(i + 1) % points.length][1] - p[1] * points[(i + 1) % points.length][0], 0);
  const sign = Math.sign(area);
  const left = points.map((_, i) => i);
  const out = [];
  while (left.length > 3) {
    const at = left.findIndex((_, k) => {
      const [a, b, c] = [left.at(k - 1), left[k], left[(k + 1) % left.length]];
      const [A, B, C] = [points[a], points[b], points[c]];
      if (cross(A, B, C) * sign <= 1e-9) return false;
      return left.every((p) => p === a || p === b || p === c
        || Math.min(cross(A, B, points[p]) * sign, cross(B, C, points[p]) * sign, cross(C, A, points[p]) * sign) < 0);
    });
    if (at < 0) throw new Error('The outline crosses itself');
    out.push([left.at(at - 1), left[at], left[(at + 1) % left.length]]);
    left.splice(at, 1);
  }
  out.push([...left]);
  return { faces: out, sign };
}

// The plane of the first mark: it leans back with the band of the hat.
const SIDE = 0.078;
const CENTRE = 0.6525;
const lean = (y) => 0.2455 - (y - 0.6185) * 0.191;
const NORMAL = [0, 0.1876, 0.9822];
const DEPTH = 0.012;

function solid(commands) {
  const flat = outline(commands);
  const { faces, sign } = triangles(flat);
  const at = ([x, y], back) => {
    const Y = CENTRE + (0.5 - y / 100) * SIDE;
    return [(x / 100 - 0.5) * SIDE, Y, lean(Y) - (back ? DEPTH : 0)];
  };
  const positions = flat.map((p) => at(p, false));
  const normals = flat.map(() => NORMAL);
  // y goes down in the drawing and up in the model, so the turn is reversed.
  const indices = faces.flatMap(([a, b, c]) => (sign > 0 ? [a, c, b] : [a, b, c]));
  flat.forEach((p, i) => {
    const q = flat[(i + 1) % flat.length];
    const length = Math.hypot(q[0] - p[0], q[1] - p[1]) * sign;
    const normal = [(q[1] - p[1]) / length, (q[0] - p[0]) / length, 0];
    const n = positions.length;
    positions.push(at(p, false), at(q, false), at(q, true), at(p, true));
    normals.push(normal, normal, normal, normal);
    indices.push(...(sign > 0 ? [n, n + 1, n + 2, n, n + 2, n + 3] : [n, n + 2, n + 1, n, n + 3, n + 2]));
  });
  return { positions, normals, indices };
}

function accessor(data, componentType, type, count, target, extra = {}) {
  const buffer = Buffer.from(data.buffer, data.byteOffset, data.byteLength);
  gltf.bufferViews.push({ buffer: 0, byteOffset: size, byteLength: buffer.length, target });
  const padding = Buffer.alloc((4 - (buffer.length % 4)) % 4);
  parts.push(buffer, padding);
  size += buffer.length + padding.length;
  gltf.accessors.push({ bufferView: gltf.bufferViews.length - 1, componentType, count, type, ...extra });
  return gltf.accessors.length - 1;
}

const mesh = gltf.meshes.find((m) => m.name === 'Zetti_Mesh');
const old = mesh.primitives.findIndex((p) => gltf.materials[p.material].name === 'Zetti_White');
const white = mesh.primitives[old].material;
const joint = glb[28 + jsonLength + gltf.bufferViews[gltf.accessors[mesh.primitives[old].attributes.JOINTS_0].bufferView].byteOffset];
gltf.materials.push({
  ...gltf.materials[white],
  name: 'Zetti_Ink',
  emissiveFactor: [0, 0, 0],
  pbrMetallicRoughness: { baseColorFactor: [0.004, 0.003, 0.009, 1], metallicFactor: 0, roughnessFactor: 0.9 },
});
const halves = [[TOP, white], [BOTTOM, gltf.materials.length - 1]].map(([commands, material]) => {
  const { positions, normals, indices } = solid(commands);
  const n = positions.length;
  const range = (pick) => [0, 1, 2].map((axis) => Math.fround(pick(...positions.map((p) => Math.fround(p[axis])))));
  return {
    attributes: {
      POSITION: accessor(new Float32Array(positions.flat()), 5126, 'VEC3', n, 34962, { min: range(Math.min), max: range(Math.max) }),
      NORMAL: accessor(new Float32Array(normals.flat()), 5126, 'VEC3', n, 34962),
      TEXCOORD_0: accessor(new Float32Array(n * 2), 5126, 'VEC2', n, 34962),
      JOINTS_0: accessor(Uint8Array.from({ length: n * 4 }, (_, i) => (i % 4 ? 0 : joint)), 5121, 'VEC4', n, 34962),
      WEIGHTS_0: accessor(Float32Array.from({ length: n * 4 }, (_, i) => (i % 4 ? 0 : 1)), 5126, 'VEC4', n, 34962),
    },
    indices: accessor(new Uint16Array(indices), 5123, 'SCALAR', indices.length, 34963),
    material,
  };
});
mesh.primitives.splice(old, 1, ...halves);
gltf.buffers[0].byteLength = size;

const json = Buffer.from(JSON.stringify(gltf));
const text = Buffer.concat([json, Buffer.alloc((4 - (json.length % 4)) % 4, ' ')]);
const head = (...values) => {
  const out = Buffer.alloc(values.length * 4);
  values.forEach((v, i) => out.writeUInt32LE(v, i * 4));
  return out;
};
writeFileSync(resolve(root, file), Buffer.concat([
  head(0x46546c67, 2, 28 + text.length + size), head(text.length, 0x4e4f534a), text, head(size, 0x004e4942), ...parts,
]));
console.log('3D hat written');
