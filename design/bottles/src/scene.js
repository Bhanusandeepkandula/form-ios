// FORM glass bottles: models + studio shading, rendered in the browser by render.mjs.
// Units are millimetres, y up, the camera looks down -z from slightly above (CAMERA_TILT).
// Glass is a custom premultiplied shader (absorption that grows with path length + Fresnel
// reflection of an analytic studio: two vertical softboxes, two rim strips, an overhead light)
// so the PNG is a true overlay: clear in the body, darker at the edges, bright streaks on top.
import * as THREE from 'three';

THREE.ColorManagement.enabled = false; // hex colours are used as-is (display values)

export const CAMERA_TILT = THREE.MathUtils.degToRad(5);

// ---------------------------------------------------------------- shading

const ENV = /* glsl */ `
float win(float x, float a, float b, float s) { return smoothstep(a - s, a + s, x) * (1.0 - smoothstep(b - s, b + s, x)); }
vec3 studio(vec3 R, float rough) {
  // azimuth from +z (towards the camera); acos keeps it exact straight behind (atan2 can wrap to 0)
  float az = (R.x < 0.0 ? -1.0 : 1.0) * acos(clamp(R.z / max(length(R.xz), 1e-5), -1.0, 1.0));
  float el = asin(clamp(R.y, -1.0, 1.0));
  float s = 0.025 + rough;
  float tall = win(el, -0.7, 0.95, 0.08 + s);
  float L = 0.01 + 0.03 * max(R.y, 0.0);
  L += 16.0 * win(az, -2.05, -1.32, s + 0.09) * tall;         // key softbox, front-left
  L += 3.0 * win(az, -0.62, -0.28, s + 0.2) * tall;           // soft broad sheen, left of centre
  L += 22.0 * win(az, -1.7, -1.6, s * 0.4) * tall;            // crisp hot line inside the key
  L += 12.0 * win(az, 1.47, 1.53, s * 0.4) * tall;            // crisp line inside the fill
  L += 9.0 * win(az, 1.36, 1.64, s + 0.03) * tall;            // narrow fill strip, front-right
  L += 4.0 * win(az, 2.66, 2.86, s) * win(el, -0.5, 0.7, s);  // rim strip, back-right
  L += 3.0 * win(az, -2.88, -2.72, s) * win(el, -0.5, 0.7, s);// rim strip, back-left
  L += 3.0 * smoothstep(0.9, 1.3, el);                        // overhead
  L += 0.6 * win(el, 0.0, 0.32, 0.05) * smoothstep(2.3, 2.7, abs(az)); // horizon behind: lights the floor
  L += 0.15 * (1.0 - smoothstep(-1.0, -0.2, el));             // floor bounce
  return vec3(L) * vec3(0.97, 0.99, 1.03);
}
`;

const VERT = /* glsl */ `
varying vec3 vN; varying vec3 vP;
void main() {
  vec4 wp = modelMatrix * vec4(position, 1.0);
  vP = wp.xyz;
  vN = normalize(mat3(modelMatrix) * normal);
  gl_Position = projectionMatrix * viewMatrix * wp;
}
`;

const GLASS_FRAG = /* glsl */ `
uniform vec3 uV; uniform float uFlip; uniform float uF0; uniform float uSigma; uniform float uBaseY; uniform float uBaseSigma;
uniform vec3 uAbs; uniform float uSpec;
varying vec3 vN; varying vec3 vP;
${ENV}
void main() {
  vec3 N = normalize(vN) * uFlip; // three flips the winding for BackSide, so gl_FrontFacing can't tell
  float c = clamp(dot(N, uV), 0.0, 1.0);
  float F = uF0 + (1.0 - uF0) * pow(1.0 - c, 5.0);
  vec3 R = reflect(-uV, N);
  vec3 E = studio(R, 0.02) * uSpec;
  float path = uSigma / max(c, 0.07);
  float inBase = vP.y < uBaseY ? smoothstep(uBaseY, uBaseY - 1.5, vP.y) : 0.0;
  path += uBaseSigma * inBase;
  float aAbs = 1.0 - exp(-path);
  vec3 rgb = uAbs * aAbs * (1.0 - F) + E * F + vec3(0.06 * inBase); // solid base glows a little
  float a = 1.0 - (1.0 - aAbs) * (1.0 - F);
  a = max(a, max(rgb.r, max(rgb.g, rgb.b)));
  gl_FragColor = vec4(min(rgb, vec3(a)), a);
}
`;

const PLASTIC_FRAG = /* glsl */ `
uniform vec3 uV; uniform vec3 uAlbedo; uniform float uRough; uniform float uSpec;
varying vec3 vN; varying vec3 vP;
${ENV}
void main() {
  vec3 N = normalize(vN); if (!gl_FrontFacing) N = -N;
  float c = clamp(dot(N, uV), 0.0, 1.0);
  float F = 0.04 + 0.96 * pow(1.0 - c, 5.0);
  vec3 R = reflect(-uV, N);
  float diff = 0.16 + 0.5 * max(N.y, 0.0)
    + 0.75 * max(dot(N, normalize(vec3(-0.75, 0.35, 0.55))), 0.0)
    + 0.35 * max(dot(N, normalize(vec3(0.8, 0.15, 0.45))), 0.0);
  vec3 col = uAlbedo * diff + F * studio(R, uRough) * uSpec * 0.55 + 0.035 * uSpec * studio(R, uRough + 0.6);
  gl_FragColor = vec4(min(col, vec3(1.0)), 1.0);
}
`;

const viewDir = new THREE.Vector3(0, Math.sin(CAMERA_TILT), Math.cos(CAMERA_TILT));

function glassMaterial(side, o = {}) {
  const m = new THREE.ShaderMaterial({
    vertexShader: VERT,
    fragmentShader: GLASS_FRAG,
    uniforms: {
      uV: { value: viewDir },
      uFlip: { value: side === THREE.BackSide ? -1 : 1 },
      uF0: { value: o.f0 ?? 0.012 },
      uSigma: { value: o.sigma ?? 0.0045 },
      uBaseY: { value: o.baseY ?? -1 },
      uBaseSigma: { value: o.baseSigma ?? 0.06 },
      uAbs: { value: new THREE.Color(o.tint ?? 0x1b2228) },
      uSpec: { value: o.spec ?? 1 },
    },
    side,
    transparent: true,
    depthWrite: false,
    depthTest: true,
    blending: THREE.CustomBlending,
    blendSrc: THREE.OneFactor,
    blendDst: THREE.OneMinusSrcAlphaFactor,
    blendSrcAlpha: THREE.OneFactor,
    blendDstAlpha: THREE.OneMinusSrcAlphaFactor,
  });
  return m;
}

function plastic(color = 0x0b0b0d, rough = 0.32, spec = 1) {
  return new THREE.ShaderMaterial({
    vertexShader: VERT,
    fragmentShader: PLASTIC_FRAG,
    uniforms: {
      uV: { value: viewDir },
      uAlbedo: { value: new THREE.Color(color) },
      uRough: { value: rough },
      uSpec: { value: spec },
    },
    side: THREE.DoubleSide,
  });
}

// ---------------------------------------------------------------- geometry

// A smooth profile through control points [r, y] (centripetal Catmull-Rom, arc-length spaced).
// Long vertical/horizontal runs get extra points near their ends so the spline can't bulge past them.
function curve(points, n = 220) {
  const dense = [points[0]];
  for (let i = 1; i < points.length; i++) {
    const [r0, y0] = points[i - 1], [r1, y1] = points[i];
    const len = Math.hypot(r1 - r0, y1 - y0);
    if (len > 12 && (Math.abs(r1 - r0) < 1e-6 || Math.abs(y1 - y0) < 1e-6)) for (const t of [1.5 / len, 1 - 1.5 / len]) dense.push([r0 + (r1 - r0) * t, y0 + (y1 - y0) * t]);
    dense.push(points[i]);
  }
  points = dense;
  const c = new THREE.CatmullRomCurve3(points.map(([r, y]) => new THREE.Vector3(r, y, 0)), false, 'centripetal');
  return c.getSpacedPoints(n).map((p) => [Math.max(0, p.x), p.y]);
}

// Sweeps a profile [r, y] around y. Each ring is a superellipse with half-width r, half-depth
// rzOf(r) and exponent nOf(r) (2 = circle). `rib` adds vertical grooves to rings in a y band.
// Normals follow the profile direction: the material is on the left while walking it.
function sweep(profile, { rzOf = (r) => r, nOf = () => 2, segments = 200, rib = null } = {}) {
  const pos = [];
  const idx = [];
  const S = segments;
  for (const [r, y] of profile) {
    const rz = rzOf(r);
    const n = nOf(r);
    const ribbed = rib && y >= rib.from && y <= rib.to;
    for (let j = 0; j < S; j++) {
      const t = (j / S) * Math.PI * 2;
      const c = Math.cos(t), s = Math.sin(t);
      let x = r * Math.sign(c) * Math.pow(Math.abs(c), 2 / n);
      let z = rz * Math.sign(s) * Math.pow(Math.abs(s), 2 / n);
      if (ribbed && r > 0) {
        const wave = Math.max(-1, Math.min(1, Math.cos(rib.count * t) * 2.2));
        const k = 1 - (rib.depth * (0.5 - 0.5 * wave)) / r;
        x *= k; z *= k;
      }
      pos.push(x, y, z);
    }
  }
  for (let i = 0; i < profile.length - 1; i++) {
    for (let j = 0; j < S; j++) {
      const a = i * S + j, b = i * S + ((j + 1) % S), c = (i + 1) * S + j, d = (i + 1) * S + ((j + 1) % S);
      idx.push(a, c, b, b, c, d);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setIndex(idx);
  // Orient: compare one face normal with the expected (dy, -dr) direction and flip if needed.
  let k = 0;
  while (k < profile.length - 1 && Math.hypot(profile[k + 1][0] - profile[k][0], profile[k + 1][1] - profile[k][1]) < 1e-6) k++;
  const [r0, y0] = profile[k], [r1, y1] = profile[k + 1];
  const p = (i) => new THREE.Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]);
  const A = p(k * S), C = p((k + 1) * S), B = p(k * S + 1);
  let nrm = new THREE.Vector3().crossVectors(C.clone().sub(A), B.clone().sub(A));
  if (nrm.lengthSq() < 1e-12) nrm = new THREE.Vector3().crossVectors(C.clone().sub(A), p((k + 1) * S + 1).sub(A));
  const expected = new THREE.Vector3(y1 - y0, -(r1 - r0), 0); // at angle 0 the radial axis is +x
  if (nrm.dot(expected) < 0) {
    for (let i = 0; i < idx.length; i += 3) { const t = idx[i + 1]; idx[i + 1] = idx[i + 2]; idx[i + 2] = t; }
    g.setIndex(idx);
  }
  g.computeVertexNormals();
  return g;
}

// A capped, optionally ribbed cylinder (screw caps, collars, lids). Built from a profile so the
// top edge is rounded and the ribs stop short of it.
function cap({ y0, y1, r, round = 1.6, ribs = 0, ribDepth = 0.8, rTop = r, segments = 240 }) {
  const prof = curve([
    [0, y0], [r - 0.8, y0], [r, y0 + 0.8], [r, y0 + 1.6],
    [rTop, y1 - round * 1.2], [rTop - round * 0.35, y1 - round * 0.35], [rTop - round * 1.2, y1], [0, y1],
  ], 160);
  return sweep(prof, { segments, rib: ribs ? { count: ribs, depth: ribDepth, from: y0 + 1.5, to: y1 - round * 1.3 } : null });
}

function tube(points, radius, closedEnds = true) {
  const c = new THREE.CatmullRomCurve3(points.map((p) => new THREE.Vector3(...p)), false, 'centripetal');
  const g = new THREE.TubeGeometry(c, 120, radius, 28, false);
  const group = [g];
  if (closedEnds) {
    for (const t of [0, 1]) {
      const s = new THREE.SphereGeometry(radius, 24, 16);
      const p = c.getPoint(t);
      s.translate(p.x, p.y, p.z);
      group.push(s);
    }
  }
  return group;
}

// ---------------------------------------------------------------- bottles

// Each bottle: outer + inner glass profiles ([r, y] control points; outer walks up from the
// bottom centre to the inner lip edge, inner walks down from there to the floor centre),
// opaque parts, the solid base height and the fill line (top of the water mask).
const B = {
  squareBottle: () => {
    const X = 56, Z = 33, neck = 15.5;
    const rzOf = (r) => (r <= neck ? r : neck + ((r - neck) * (Z - neck)) / (X - neck));
    const nOf = (r) => 2 + 4.5 * THREE.MathUtils.smoothstep(r, 18, 36);
    return {
      rzOf, nOf,
      outer: [[0, 0], [50, 0], [54.2, 0.7], [56, 4], [56, 100], [56, 191], [55.2, 195.2], [52, 197], [44, 197.4], [24, 197.6], [17.5, 198.2], [15.5, 200.5], [15.5, 214], [12.5, 214]],
      inner: [[12.5, 214], [12.5, 201], [13.8, 198.6], [20, 194.6], [44, 194], [51.4, 193.6], [53, 190.5], [53, 100], [53, 11.5], [51.8, 9], [48, 8.5], [0, 8.5]],
      base: 8.5,
      fill: 192.5,
      parts: [{ geo: cap({ y0: 198.6, y1: 227, r: 20, ribs: 72, ribDepth: 0.7, round: 1.4 }) }],
    };
  },

  slimGlass: () => ({
    outer: [[0, 0], [28, 0], [30.4, 0.8], [31, 3], [37.8, 146], [38.3, 149.2], [37.6, 150.5], [36.4, 150.2]],
    inner: [[36.4, 150.2], [36.0, 147], [29.7, 18], [28.6, 14.8], [25, 14.2], [0, 14.2]],
    base: 14.2,
    baseSigma: 0.08,
    fill: 141,
    parts: [],
  }),

  glassBottle: () => ({
    outer: [[0, 0], [39, 0], [43, 0.8], [44, 5], [44, 150], [43.4, 165], [39, 182], [28, 198], [19, 208], [15, 216], [14, 224], [14, 246], [15.2, 247], [15.2, 251], [14, 252], [11, 252]],
    inner: [[11, 252], [11, 224], [12, 214], [16, 206], [25, 196.5], [36, 181], [40.6, 166], [41.2, 150], [41.2, 12], [40, 10], [34, 9.5], [0, 9.5]],
    base: 9.5,
    fill: 238,
    parts: [{ geo: cap({ y0: 240, y1: 268, r: 17.2, ribs: 60, ribDepth: 0.55, round: 1.3 }) }],
  }),

  tumbler: () => ({
    outer: [[0, 0], [32, 0], [34.6, 1], [35.2, 4], [35.5, 48], [37, 56], [46, 70], [48, 82], [50, 190], [50, 198], [47, 198]],
    inner: [[47, 198], [47, 190], [47, 82], [45, 71], [35, 57.5], [32.6, 49], [32.4, 13], [31, 11], [27, 10.5], [0, 10.5]],
    base: 10.5,
    fill: 193,
    parts: [
      { geo: cap({ y0: 194.5, y1: 205, r: 52.6, round: 1.2, ribs: 0 }) },
      { geo: cap({ y0: 203.5, y1: 214, r: 51.2, rTop: 50.4, round: 3.2 }) },
      { geo: cap({ y0: 213.5, y1: 218, r: 9.5, round: 1.5 }), x: 14 },
      { geo: cap({ y0: 217, y1: 262, r: 4.3, round: 1.2, segments: 64 }), x: 14 },
      ...tube([[49.2, 176], [62, 179], [75, 172], [79, 154], [79, 124], [74, 108], [60, 102], [48.5, 104]], 6.2).map((geo) => ({ geo })),
    ],
  }),

  sport: () => ({
    outer: [[0, 0], [35, 0], [39, 1.2], [40, 6], [40, 66], [40, 134], [40, 176], [39, 186], [35, 192.5], [30, 195.8], [29, 197.5], [29, 214], [26, 214]],
    inner: [[26, 214], [26, 197], [27, 194.6], [33.4, 190], [36.8, 183], [37.2, 176], [37.2, 134], [37.2, 66], [37.2, 10], [36, 8], [32, 7.5], [0, 7.5]],
    base: 7.5,
    fill: 188,
    parts: [
      { geo: cap({ y0: 193.5, y1: 212.5, r: 33.5, ribs: 64, ribDepth: 0.7, round: 1.2 }) },
      { geo: sweep(curve([[0, 212], [30.5, 212], [31, 214], [31, 228], [29.6, 235], [24, 238.6], [0, 239]], 120), { rzOf: (r) => r * 0.9, nOf: () => 3.4 }) },
      { geo: new THREE.CapsuleGeometry(3.1, 9, 8, 24), rotZ: Math.PI / 2, pos: [0, 224.5, 27.4], color: 0xeeff3a, rough: 0.4, spec: 0.6 },
      { geo: new THREE.TorusGeometry(12.5, 3.2, 24, 96), pos: [35, 222, -2], rotY: 1.05 },
    ],
  }),

  flask: () => ({
    outer: [[0, 0], [38, 0], [41.4, 1], [42, 5], [42, 163], [41.2, 172], [37, 179.5], [31, 183.5], [29.5, 186], [29.5, 200], [27, 200]],
    inner: [[27, 200], [27, 186], [28, 183], [34.5, 179.2], [38.8, 172], [39.2, 163], [39.2, 11], [38, 9], [34, 8.5], [0, 8.5]],
    base: 8.5,
    fill: 179,
    parts: [
      { geo: cap({ y0: 183.5, y1: 207, r: 32, ribs: 80, ribDepth: 0.75, round: 1.2 }) },
      { geo: cap({ y0: 206, y1: 229, r: 31.2, rTop: 30.4, round: 4 }) },
      { geo: cap({ y0: 228, y1: 234, r: 8, round: 1.5, segments: 64 }) },
      { geo: new THREE.TorusGeometry(10.5, 3.4, 24, 96), pos: [0, 241, 0], rotY: 0.55 },
    ],
  }),

  carafe: () => ({
    outer: [[0, 0], [38, 0], [42, 1.5], [50, 9], [58, 23], [62, 42], [62, 56], [58.5, 78], [48, 99], [32, 116], [21, 128], [17.5, 138], [17, 172], [18, 182], [21.5, 186.5], [22, 189], [20.5, 190.5], [15, 190.2]],
    inner: [[15, 190.2], [14.6, 188], [14.6, 172], [14.8, 139], [18.2, 130], [29.4, 118], [45.6, 101.5], [55.6, 80.5], [59.2, 57], [59.2, 42], [55.4, 25], [48, 13], [40, 8.6], [35, 7.2], [0, 7.2]],
    base: 7.2,
    fill: 165,
    parts: [
      { geo: cap({ y0: 176, y1: 192, r: 14.5, round: 0.8 }) },
      { geo: cap({ y0: 190, y1: 196.5, r: 19.5, ribs: 72, ribDepth: 0.6, round: 1.2 }) },
      { geo: sweep(curve([[0, 196], [9, 196], [8, 201], [11.5, 207], [11, 210.5], [7, 212.5], [0, 213]], 100)) },
    ],
  }),

  kidCup: () => ({
    outer: [[0, 0], [26, 0], [29.2, 1], [30, 5], [32, 86], [32, 94], [29.6, 94]],
    inner: [[29.6, 94], [29.6, 86], [27.7, 11], [26.5, 9], [22, 8.5], [0, 8.5]],
    base: 8.5,
    fill: 85,
    parts: [
      { geo: cap({ y0: 88.5, y1: 99, r: 34, ribs: 84, ribDepth: 0.6, round: 1 }) },
      { geo: sweep(curve([[0, 98], [33.4, 98], [32.6, 103.5], [27, 110], [16, 113.5], [0, 114.5]], 120)) },
      { geo: sweep(curve([[0, 108], [9.5, 108], [9, 128], [7.6, 135.5], [4, 138.6], [0, 139]], 120), { rzOf: (r) => r * 0.62, nOf: () => 2.6 }) },
      ...tube([[-30.5, 79], [-44, 80], [-52, 71], [-53.5, 56], [-50.5, 41], [-41, 33.5], [-29.5, 34]], 5.4).map((geo) => ({ geo })),
      ...tube([[30.5, 79], [44, 80], [52, 71], [53.5, 56], [50.5, 41], [41, 33.5], [29.5, 34]], 5.4).map((geo) => ({ geo })),
    ],
  }),
};

export const STYLES = Object.keys(B);

// ---------------------------------------------------------------- rendering

let renderer;
function getRenderer(w, h) {
  if (!renderer) {
    renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, premultipliedAlpha: true, preserveDrawingBuffer: true });
    renderer.setPixelRatio(1);
    renderer.outputColorSpace = THREE.LinearSRGBColorSpace; // shaders write display values directly
    document.body.appendChild(renderer.domElement);
  }
  renderer.setSize(w, h, false);
  renderer.setClearColor(0x000000, 0);
  return renderer;
}

export function buildScene(style) {
  const d = B[style]();
  const prof = { rzOf: d.rzOf, nOf: d.nOf };
  const outer = sweep(curve(d.outer, 260), prof);
  const inner = sweep(curve(d.inner, 260), prof);
  const gOpts = { baseY: d.base, baseSigma: d.baseSigma ?? 0.06 };
  const scene = new THREE.Scene();
  // far to near: outer back faces, inner front faces (far inner wall), inner back faces, outer front faces
  const layers = [
    new THREE.Mesh(outer, glassMaterial(THREE.BackSide, gOpts)),
    new THREE.Mesh(inner, glassMaterial(THREE.FrontSide, gOpts)),
    new THREE.Mesh(inner, glassMaterial(THREE.BackSide, gOpts)),
    new THREE.Mesh(outer, glassMaterial(THREE.FrontSide, gOpts)),
  ];
  layers.forEach((m, i) => { m.renderOrder = 10 + i; scene.add(m); });
  for (const p of d.parts) {
    const m = new THREE.Mesh(p.geo, plastic(p.color ?? 0x0c0c0e, p.rough ?? 0.3, p.spec ?? 1));
    if (p.x) m.position.x = p.x;
    if (p.pos) m.position.set(...p.pos);
    if (p.rotZ) m.rotation.z = p.rotZ;
    if (p.rotY) m.rotation.y = p.rotY;
    m.renderOrder = 0;
    scene.add(m);
  }
  // Water mask: the inner volume up to the fill line, closed with a lid.
  const innerPts = curve(d.inner, 400).slice().reverse(); // floor centre -> lip
  const maskProf = [];
  for (let i = 0; i < innerPts.length; i++) {
    const [r, y] = innerPts[i];
    if (y <= d.fill) { maskProf.push([r, y]); continue; }
    const [r0, y0] = innerPts[i - 1];
    const t = (d.fill - y0) / (y - y0);
    maskProf.push([r0 + (r - r0) * t, d.fill]);
    break;
  }
  maskProf.push([0, d.fill]);
  const mask = new THREE.Mesh(sweep(maskProf, prof), new THREE.MeshBasicMaterial({ color: 0xffffff, side: THREE.DoubleSide }));
  return { scene, mask, d };
}

// Renders one style. Returns base64 RGBA (premultiplied, bottom-up rows) for glass and mask.
export function renderStyle(style, { width, height, margin, only = null }) {
  const { scene, mask } = buildScene(style);
  if (only) scene.children.forEach((c, i) => { c.visible = only.includes(i); });
  const cam = new THREE.OrthographicCamera(-1, 1, 1, -1, 1, 4000);
  cam.position.copy(viewDir).multiplyScalar(1500).add(new THREE.Vector3(0, 120, 0));
  cam.lookAt(0, 120, 0);
  cam.updateMatrixWorld();
  // fit: view-space bounds of every vertex
  scene.updateMatrixWorld(true);
  const inv = cam.matrixWorldInverse;
  const box = new THREE.Box2(new THREE.Vector2(Infinity, Infinity), new THREE.Vector2(-Infinity, -Infinity));
  const v = new THREE.Vector3();
  scene.traverse((o) => {
    if (!o.isMesh) return;
    const a = o.geometry.attributes.position;
    for (let i = 0; i < a.count; i++) {
      v.fromBufferAttribute(a, i).applyMatrix4(o.matrixWorld).applyMatrix4(inv);
      box.expandByPoint(new THREE.Vector2(v.x, v.y));
    }
  });
  const bw = box.max.x - box.min.x, bh = box.max.y - box.min.y;
  const scale = Math.min((width - 2 * margin) / bw, (height - 2 * margin) / bh); // px per mm
  const cx = (box.min.x + box.max.x) / 2, cy = (box.min.y + box.max.y) / 2;
  cam.left = cx - width / 2 / scale; cam.right = cx + width / 2 / scale;
  cam.top = cy + height / 2 / scale; cam.bottom = cy - height / 2 / scale;
  cam.updateProjectionMatrix();

  const r = getRenderer(width, height);
  const gl = r.getContext();
  const read = () => {
    const px = new Uint8Array(width * height * 4);
    gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, px);
    let s = '';
    for (let i = 0; i < px.length; i += 0x8000) s += String.fromCharCode.apply(null, px.subarray(i, i + 0x8000));
    return btoa(s);
  };
  r.render(scene, cam);
  const glass = read();
  const maskScene = new THREE.Scene();
  maskScene.add(mask);
  r.render(maskScene, cam);
  const maskPx = read();
  return { glass, mask: maskPx, scale, bboxPx: [bw * scale, bh * scale] };
}
