import * as THREE from 'three';
import { ALL_ROADS } from './districts.js';
import { CONFIG } from './config.js';

const LIGHT_CFG = CONFIG.lighting || {};

const ROAD_HALF = 7;
const CITY_LIMIT = 238;
const LANE_CENTERS = [1.8, 5.0];
const laneOffset = (dir, laneIndex = 0) => dir * LANE_CENTERS[laneIndex ? 1 : 0];
const VEHICLE_ROADS = ALL_ROADS.filter(v => v !== 0);
const vehicles = [];
const signalNodes = [];
const dummy = new THREE.Object3D();
let bodyMesh, cabinMesh, wheelMesh, detailMesh, redMesh, greenMesh;
let headlightMesh, beamMesh, headlightPoolMesh, streetBulbMaterial, beamMaterial, headlightPoolMaterial, glowPoolMaterial;
const streetPointLights = [];
let nightAmount = 0, targetNight = 0;
let trafficTime = 0;
const exits = { gate: 0, parking: 0, station: 0 };

const TYPES = {
  private: { size: [1.32, 0.52, 2.9], speed: 9.0, cabin: [1.16, 0.42, 1.55, 0.32], colors: [0x8f2f2a, 0x2e5580, 0xd8dad6, 0x22262a, 0x46603f, 0x6e6e72, 0x7a4a2e, 0x33384b] },
  suv:     { size: [1.44, 0.72, 3.3], speed: 8.4, cabin: [1.3, 0.5, 2.0, 0.5],   colors: [0x35404a, 0x5b6a58, 0x8f2f2a, 0xc8cbd0, 0x3e3a33] },
  van:     { size: [1.5, 0.95, 3.7], speed: 7.6, cabin: [1.34, 0.55, 2.5, 0.7],  colors: [0xd8dad6, 0x9aa3aa, 0x5b7888, 0x8a5560] },
  taxi:    { size: [1.35, 0.5, 2.9], speed: 8.8, cabin: [1.16, 0.42, 1.55, 0.32], colors: [0xd8a52f] },
  bus:     { size: [1.8, 1.35, 6.4], speed: 6.8, cabin: [1.7, 0.32, 5.6, 1.2],   colors: [0x3a7a5a] },
  truck:   { size: [1.75, 1.2, 5.2], speed: 7.2, cabin: [1.6, 0.85, 1.6, 2.6],   colors: [0x657b82, 0x8b775c, 0x59676c] },
  fire:    { size: [1.7, 0.95, 4.6], speed: 7.8, cabin: [1.55, 0.6, 1.7, 0.4],   colors: [0xc93c32] },
  ambulance:{ size: [1.6, 0.9, 4.0], speed: 8.4, cabin: [1.45, 0.55, 2.9, 0.55], colors: [0xeeeeea] },
};
const TYPE_NAMES = Object.keys(TYPES);
// 私家车占比高（真实车流），特种车低频
const TYPE_WEIGHTS = { private: 30, suv: 18, van: 10, taxi: 10, bus: 6, truck: 12, fire: 4, ambulance: 4 };
const TYPE_BAG = [];
for (const [t, w] of Object.entries(TYPE_WEIGHTS)) for (let k = 0; k < w; k++) TYPE_BAG.push(t);

const PARKING_POINTS = [
  { axis: 'z', road: 200, p: -50, dir: 1, kind: 'parking' },
  { axis: 'x', road: 100, p: 150, dir: -1, kind: 'parking' },
  { axis: 'z', road: 100, p: -150, dir: 1, kind: 'parking' },
  { axis: 'x', road: -200, p: -150, dir: 1, kind: 'station' },
];

export function isPedestrianAllowed(x, z) {
  const vertical = ALL_ROADS.find(road => Math.abs(x - road) <= ROAD_HALF);
  const horizontal = ALL_ROADS.find(road => Math.abs(z - road) <= ROAD_HALF);
  if (vertical === undefined && horizontal === undefined) return true;
  if (vertical === 0 || horizontal === 0) return true;
  if (vertical !== undefined && ALL_ROADS.some(road => Math.abs(z - (road - 9)) < 2 || Math.abs(z - (road + 9)) < 2)) return true;
  if (horizontal !== undefined && ALL_ROADS.some(road => Math.abs(x - (road - 9)) < 2 || Math.abs(x - (road + 9)) < 2)) return true;
  return false;
}

function transform(x, y, z, sx, sy, sz, ry = 0) { return { x, y, z, sx, sy, sz, ry }; }
function instancedBoxes(parent, transforms, material) {
  if (!transforms.length) return null;
  const mesh = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 1, 1), material, transforms.length);
  transforms.forEach((t, i) => {
    dummy.position.set(t.x, t.y, t.z); dummy.rotation.set(0, t.ry || 0, 0); dummy.scale.set(t.sx, t.sy, t.sz);
    dummy.updateMatrix(); mesh.setMatrixAt(i, dummy.matrix);
  });
  mesh.instanceMatrix.needsUpdate = true; mesh.receiveShadow = true; parent.add(mesh); return mesh;
}

function buildMarkings(group) {
  const white = [], yellow = [], cement = [], arrows = [];
  const L = CITY_LIMIT * 2 + 16;
  for (const road of VEHICLE_ROADS) {
    for (const side of [-1, 1]) {
      yellow.push(transform(road + side * 0.13, 0.073, 0, 0.09, 0.018, L));
      yellow.push(transform(0, 0.074, road + side * 0.13, L, 0.018, 0.09));
      white.push(transform(road + side * 6.65, 0.073, 0, 0.12, 0.018, L));
      white.push(transform(0, 0.074, road + side * 6.65, L, 0.018, 0.12));
      for (let p = -CITY_LIMIT; p < CITY_LIMIT; p += 8) {
        white.push(transform(road + side * 3.5, 0.075, p, 0.1, 0.018, 3.6));
        white.push(transform(p, 0.076, road + side * 3.5, 3.6, 0.018, 0.1));
      }
    }
    const cuts = [-260, ...ALL_ROADS, 260];
    for (let i = 0; i < cuts.length - 1; i++) {
      const start = cuts[i] + 11, end = cuts[i + 1] - 11;
      if (end <= start) continue;
      const mid = (start + end) / 2, len = end - start;
      for (const side of [-1, 1]) {
        cement.push(transform(road + side * 8.5, 0.055, mid, 3, 0.09, len));
        cement.push(transform(mid, 0.055, road + side * 8.5, len, 0.09, 3));
      }
    }
    for (const cross of ALL_ROADS) for (const dir of [-1, 1]) for (const laneIndex of [0, 1]) {
      const turnBias = ((Math.abs(road + cross) / 100) | 0) % 3 - 1;
      arrows.push({ axis: 'z', road, cross, dir, laneIndex, turnBias });
      arrows.push({ axis: 'x', road, cross, dir, laneIndex, turnBias: -turnBias });
    }
  }
  for (const v of ALL_ROADS) for (const h of ALL_ROADS) {
    if (v === 0 && h === 0) continue;
    for (const side of [-1, 1]) {
      for (let i = 0; i < 11; i++) {
        white.push(transform(v - 6 + i * 1.2, 0.082, h + side * 9, 0.65, 0.02, 3));
        white.push(transform(v + side * 9, 0.083, h - 6 + i * 1.2, 3, 0.02, 0.65));
      }
      white.push(transform(v - side * 3.4, 0.08, h + side * 10.5, 6.4, 0.02, 0.22));
      white.push(transform(v + side * 10.5, 0.08, h - side * 3.4, 0.22, 0.02, 6.4));
    }
  }
  instancedBoxes(group, cement, new THREE.MeshStandardMaterial({ color: 0xa6a8a5, roughness: 1 }));
  instancedBoxes(group, white, new THREE.MeshBasicMaterial({ color: 0xf1f0e8 }));
  instancedBoxes(group, yellow, new THREE.MeshBasicMaterial({ color: 0xe8b83f }));

  const shape = new THREE.Shape();
  shape.moveTo(0, 1.25); shape.lineTo(0.55, 0.45); shape.lineTo(0.2, 0.45);
  shape.lineTo(0.2, -1); shape.lineTo(-0.2, -1); shape.lineTo(-0.2, 0.45); shape.lineTo(-0.55, 0.45); shape.closePath();
  const geometry = new THREE.ShapeGeometry(shape); geometry.rotateX(-Math.PI / 2);
  const mesh = new THREE.InstancedMesh(geometry, new THREE.MeshBasicMaterial({ color: 0xffffff, side: THREE.DoubleSide }), arrows.length);
  arrows.forEach((a, i) => {
    const lane = laneOffset(a.dir, a.laneIndex);
    // Right-hand traffic: forward × up points to the road edge.
    const x = a.axis === 'z' ? a.road - lane : a.cross - a.dir * 14;
    const z = a.axis === 'z' ? a.cross - a.dir * 14 : a.road + lane;
    let yaw = a.axis === 'z' ? (a.dir > 0 ? Math.PI : 0) : (a.dir > 0 ? -Math.PI / 2 : Math.PI / 2);
    yaw += a.turnBias * Math.PI / 2;
    dummy.position.set(x, 0.088, z); dummy.rotation.set(0, yaw, 0); dummy.scale.set(0.85, 0.85, 0.85); dummy.updateMatrix(); mesh.setMatrixAt(i, dummy.matrix);
  });
  mesh.instanceMatrix.needsUpdate = true; group.add(mesh);
}

function signalGreen(axis) {
  const phase = trafficTime % 16;
  return axis === 'z' ? phase < 7 : phase >= 8 && phase < 15;
}

function buildSignals(group) {
  const poles = [];
  for (const v of VEHICLE_ROADS) for (const h of ALL_ROADS) {
    signalNodes.push({ x: v + 8.5, z: h + 8.5, axis: 'z' }, { x: v - 8.5, z: h - 8.5, axis: 'x' });
    poles.push(transform(v + 8.5, 1.5, h + 8.5, 0.12, 3, 0.12), transform(v - 8.5, 1.5, h - 8.5, 0.12, 3, 0.12));
    poles.push(transform(v + 8.5, 2.9, h + 8.5, 0.65, 0.95, 0.25), transform(v - 8.5, 2.9, h - 8.5, 0.65, 0.95, 0.25));
  }
  instancedBoxes(group, poles, new THREE.MeshStandardMaterial({ color: 0x343b3c, roughness: 0.8 }));
  const geometry = new THREE.SphereGeometry(0.2, 8, 6);
  redMesh = new THREE.InstancedMesh(geometry, new THREE.MeshBasicMaterial({ color: 0xff3c2f }), signalNodes.length);
  greenMesh = new THREE.InstancedMesh(geometry, new THREE.MeshBasicMaterial({ color: 0x58e37b }), signalNodes.length);
  redMesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage); greenMesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
  group.add(redMesh, greenMesh);
}

function signBoard(group, text, x, z, width = 3.8, color = '#286293') {
  const canvas = document.createElement('canvas'); canvas.width = 512; canvas.height = 160;
  const ctx = canvas.getContext('2d'); ctx.fillStyle = color; ctx.fillRect(0, 0, 512, 160);
  ctx.strokeStyle = '#fff'; ctx.lineWidth = 8; ctx.strokeRect(8, 8, 496, 144);
  ctx.fillStyle = '#fff'; ctx.font = 'bold 40px sans-serif'; ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillText(text, 256, 82);
  const texture = new THREE.CanvasTexture(canvas); texture.colorSpace = THREE.SRGBColorSpace;
  const sign = new THREE.Mesh(new THREE.PlaneGeometry(width, width * 0.3125), new THREE.MeshBasicMaterial({ map: texture, side: THREE.DoubleSide }));
  sign.position.set(x, 3.2, z); group.add(sign);
  const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.06, 0.08, 2.8, 8), new THREE.MeshStandardMaterial({ color: 0x4b5253 }));
  pole.position.set(x, 1.4, z); group.add(pole);
}

function buildRoadSigns(group) {
  for (const args of [['中央商业街 步行优先',-7,9],['学校区域 减速慢行',-92,-92],['工业区 货车通行',186,-95],['全城限速 40',58,8]]) signBoard(group, ...args);
  for (const v of VEHICLE_ROADS) for (const h of ALL_ROADS) {
    if (Math.abs(v) > 200 || Math.abs(h) > 200) continue;
    const vi = ALL_ROADS.indexOf(v) + 1, hi = ALL_ROADS.indexOf(h) + 1;
    signBoard(group, `经${vi}路 / 纬${hi}路`, v + 9.2, h - 9.2, 2.4, '#287052');
  }
}

function buildStreetLights(group) {
  const poles = [], bulbs = [];
  const SL = LIGHT_CFG.street || {};
  const poolLong = Number(SL.poolSize?.[0] ?? 17), poolShort = Number(SL.poolSize?.[1] ?? 11);
  const jitter = Number(SL.jitter ?? 0.16);
  for (const road of ALL_ROADS) for (const axis of ['x', 'z']) {
    for (let p = -220; p <= 220; p += 44) for (const side of [-1, 1]) {
      const x = axis === 'z' ? road + side * 10.5 : p;
      const z = axis === 'z' ? p : road + side * 10.5;
      poles.push(transform(x, 2.4, z, 0.1, 4.8, 0.1));
      poles.push(transform(x, 4.65, z, 0.75, 0.08, 0.08));
      bulbs.push({ x, z, axis });
    }
  }
  instancedBoxes(group, poles, new THREE.MeshStandardMaterial({ color: 0x3d4445, roughness: 0.8 }));
  streetBulbMaterial = new THREE.MeshStandardMaterial({ color: 0x77776b, emissive: 0xffd58a, emissiveIntensity: 0, roughness: 0.45 });
  const bulbMesh = new THREE.InstancedMesh(new THREE.SphereGeometry(0.2, 8, 6), streetBulbMaterial, bulbs.length);
  bulbs.forEach((p, i) => {
    dummy.position.set(p.x, 4.55, p.z); dummy.rotation.set(0, 0, 0); dummy.scale.set(1, 1, 1); dummy.updateMatrix(); bulbMesh.setMatrixAt(i, dummy.matrix);
  });
  bulbMesh.instanceMatrix.needsUpdate = true; group.add(bulbMesh);

  // 贴地光池：沿道路拉长的椭圆 + 多段柔和衰减，避免正圆死白贴片。
  // 每盏灯用 instanceColor 做亮度微差，打散整齐划一的贴纸感。
  const poolCv = document.createElement('canvas'); poolCv.width = poolCv.height = 128;
  const pctx = poolCv.getContext('2d');
  const pgrd = pctx.createRadialGradient(64, 64, 0, 64, 64, 62);
  pgrd.addColorStop(0,    'rgba(255,226,168,0.42)');
  pgrd.addColorStop(0.18, 'rgba(255,214,150,0.26)');
  pgrd.addColorStop(0.45, 'rgba(255,202,140,0.10)');
  pgrd.addColorStop(0.75, 'rgba(255,196,135,0.025)');
  pgrd.addColorStop(1,    'rgba(255,190,130,0)');
  pctx.fillStyle = pgrd; pctx.fillRect(0, 0, 128, 128);
  const poolTex = new THREE.CanvasTexture(poolCv); poolTex.colorSpace = THREE.SRGBColorSpace;
  glowPoolMaterial = new THREE.MeshBasicMaterial({
    map: poolTex, transparent: true, opacity: 0, depthWrite: false,
    blending: THREE.AdditiveBlending, fog: false, side: THREE.DoubleSide,
  });
  if (SL.poolColor) glowPoolMaterial.color.setHex(Number(SL.poolColor));
  const poolMesh = new THREE.InstancedMesh(new THREE.PlaneGeometry(1, 1), glowPoolMaterial, bulbs.length);
  bulbs.forEach((p, i) => {
    // plane 经 rotateX(-90°) 后局部 y 对应世界 -z：sx 为世界 X 尺寸，sy 为世界 Z 尺寸
    const sx = p.axis === 'z' ? poolShort : poolLong;
    const sz = p.axis === 'z' ? poolLong : poolShort;
    dummy.position.set(p.x, 0.06, p.z); dummy.rotation.set(-Math.PI / 2, 0, 0); dummy.scale.set(sx, sz, 1);
    dummy.updateMatrix(); poolMesh.setMatrixAt(i, dummy.matrix);
    const n = Math.sin(i * 12.9898) * 43758.5453;
    const rand = n - Math.floor(n);                 // 0..1，保证亮度微差为正
    const v = 1 - jitter / 2 + rand * jitter;
    poolMesh.setColorAt(i, new THREE.Color(v, v, v));
  });
  poolMesh.instanceMatrix.needsUpdate = true;
  if (poolMesh.instanceColor) poolMesh.instanceColor.needsUpdate = true;
  poolMesh.renderOrder = 3;
  group.add(poolMesh);
  for (const road of [-100, 100]) for (const cross of [-100, 100]) {
    const light = new THREE.PointLight(0xffc87c, 0, 22, 2);
    light.position.set(road + 4, 4.4, cross + 4); light.castShadow = false; light.visible = false;
    streetPointLights.push(light); group.add(light);
  }
}

function spawnPoints() {
  const points = [...PARKING_POINTS];
  for (const road of VEHICLE_ROADS) for (const axis of ['x', 'z']) for (const side of [-1, 1]) {
    points.push({ axis, road, p: side * 236, dir: -side, kind: 'gate' });
  }
  return points;
}
const SPAWN_POINTS = spawnPoints();

function applySpawn(v, point) {
  v.axis = point.axis; v.road = point.road; v.p = point.p; v.dir = point.dir;
  v.laneIndex = v.laneIndex || 0; v.lane = laneOffset(point.dir, v.laneIndex);
  v.speed = 0; v.active = true; v.turn = null; v.respawnT = 0; v.spawnKind = point.kind;
}

function buildVehicles(group) {
  for (let i = 0; i < 64; i++) {
    const axis = i % 2 ? 'x' : 'z';
    const road = VEHICLE_ROADS[(i >> 1) % VEHICLE_ROADS.length];
    const dir = i % 4 < 2 ? 1 : -1;
    const laneIndex = (i >> 2) % 2;
    const type = TYPE_BAG[i % TYPE_BAG.length];
    const spec = TYPES[type];
    vehicles.push({
      axis, road, dir, laneIndex, lane: laneOffset(dir, laneIndex), p: -220 + (i % 16) * 28,
      speed: 2 + i % 4, targetSpeed: spec.speed * (0.9 + (i % 3) * 0.08), type,
      color: spec.colors[i % spec.colors.length], active: true, respawnT: 0, turn: null, exitAtGate: i % 5 === 0,
    });
  }
  const count = vehicles.length;
  bodyMesh = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.58, metalness: 0.12 }), count);
  cabinMesh = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshStandardMaterial({ color: 0x9fb3bc, roughness: 0.3, metalness: 0.08 }), count);
  detailMesh = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.65 }), count);
  wheelMesh = new THREE.InstancedMesh(new THREE.CylinderGeometry(0.31, 0.31, 0.22, 14), new THREE.MeshStandardMaterial({ color: 0x17191a, roughness: 0.95 }), count * 4);
  headlightMesh = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshStandardMaterial({ color: 0xfff2c2, emissive: 0xffd88a, emissiveIntensity: 2.4 }), count * 2);

  // 体积光柱：从大灯向前下方扩散的锥筒，顶点 alpha 沿轴向衰减；
  // 替代原先贴地的矩形渐变贴片（那个像一块发光地毯）。
  const HL = LIGHT_CFG.headlight || {};
  const beamLen = Number(HL.beamLength ?? 9);
  const beamColor = new THREE.Color(Number(HL.color ?? 0xfff0cf));
  const beamGeometry = makeBeamGeometry(beamLen, beamColor);
  beamMaterial = new THREE.MeshBasicMaterial({
    vertexColors: true, transparent: true, opacity: 0, depthWrite: false,
    side: THREE.DoubleSide, blending: THREE.AdditiveBlending, fog: false,
  });
  beamMesh = new THREE.InstancedMesh(beamGeometry, beamMaterial, count);

  // 地面光斑：车头前方柔和椭圆，替代贴片矩形；沿车行方向拉长。
  const spotCv = document.createElement('canvas'); spotCv.width = spotCv.height = 128;
  const sctx = spotCv.getContext('2d');
  const sgrd = sctx.createRadialGradient(64, 64, 0, 64, 64, 62);
  sgrd.addColorStop(0,    'rgba(255,246,214,0.38)');
  sgrd.addColorStop(0.25, 'rgba(255,238,198,0.20)');
  sgrd.addColorStop(0.6,  'rgba(255,230,185,0.05)');
  sgrd.addColorStop(1,    'rgba(255,225,180,0)');
  sctx.fillStyle = sgrd; sctx.fillRect(0, 0, 128, 128);
  const spotTex = new THREE.CanvasTexture(spotCv); spotTex.colorSpace = THREE.SRGBColorSpace;
  headlightPoolMaterial = new THREE.MeshBasicMaterial({
    map: spotTex, transparent: true, opacity: 0, depthWrite: false,
    blending: THREE.AdditiveBlending, fog: false, side: THREE.DoubleSide,
  });
  if (HL.color) headlightPoolMaterial.color.setHex(Number(HL.color));
  const spotGeo = new THREE.PlaneGeometry(1, 1); spotGeo.rotateX(-Math.PI / 2);
  headlightPoolMesh = new THREE.InstancedMesh(spotGeo, headlightPoolMaterial, count);

  for (const mesh of [bodyMesh, cabinMesh, detailMesh, wheelMesh, headlightMesh, beamMesh, headlightPoolMesh]) mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
  vehicles.forEach((v, i) => {
    bodyMesh.setColorAt(i, new THREE.Color(v.color));
    detailMesh.setColorAt(i, new THREE.Color(v.type === 'ambulance' ? 0xd94037 : v.type === 'taxi' ? 0x222222 : v.type === 'fire' ? 0xd8d8d0 : 0x555b58));
  });
  bodyMesh.instanceColor.needsUpdate = detailMesh.instanceColor.needsUpdate = true;
  group.add(bodyMesh, cabinMesh, detailMesh, wheelMesh, headlightMesh, beamMesh, headlightPoolMesh);
}

/**
 * 锥筒光束：局部 +Z 为车头朝向，灯位在原点。
 * 半径随距离扩张、中心线下沉，顶端更亮并向远端衰减；RGBA 顶点色控制轴向 alpha。
 */
function makeBeamGeometry(length, color) {
  const rings = [
    { z: 0.0,            r: 0.12, y: 0.0,   a: 0.95 },
    { z: length * 0.18,  r: 0.34, y: -0.06, a: 0.55 },
    { z: length * 0.55,  r: 0.78, y: -0.22, a: 0.20 },
    { z: length,         r: 1.30, y: -0.42, a: 0.0  },
  ];
  const SEG = 8;
  const pos = [], col = [], idx = [];
  for (const ring of rings) {
    for (let s = 0; s < SEG; s++) {
      const ang = (s / SEG) * Math.PI * 2;
      pos.push(Math.cos(ang) * ring.r, ring.y + Math.sin(ang) * ring.r * 0.55, ring.z);
      col.push(color.r, color.g, color.b, ring.a);
    }
  }
  for (let k = 0; k < rings.length - 1; k++) {
    for (let s = 0; s < SEG; s++) {
      const a = k * SEG + s, b = k * SEG + (s + 1) % SEG;
      const c = (k + 1) * SEG + s, d = (k + 1) * SEG + (s + 1) % SEG;
      idx.push(a, c, b, b, c, d);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('color', new THREE.Float32BufferAttribute(col, 4));
  g.setIndex(idx);
  return g;
}

function nextIntersection(v) {
  let nearest = Infinity, intersection = 0;
  for (const cross of ALL_ROADS) {
    const d = (cross - v.p) * v.dir;
    if (d > 0 && d < nearest) { nearest = d; intersection = cross; }
  }
  return { distance: nearest, intersection };
}

function basePose(v) {
  return {
    // 右侧通行：车身右侧朝向路缘，左转/右转/掉头均复用此坐标。
    x: v.axis === 'x' ? v.p : v.road - v.lane,
    z: v.axis === 'z' ? v.p : v.road + v.lane,
    yaw: v.axis === 'x' ? (v.dir > 0 ? Math.PI / 2 : -Math.PI / 2) : (v.dir > 0 ? 0 : Math.PI),
  };
}

function beginTurn(v, cross) {
  if (cross === 0 || v.turn) return;
  const from = basePose(v), newAxis = v.axis === 'x' ? 'z' : 'x', newDir = Math.random() < 0.5 ? -1 : 1;
  const laneIndex = v.laneIndex || 0;
  const next = { axis: newAxis, road: cross, p: v.road + newDir * 10, dir: newDir, laneIndex, lane: laneOffset(newDir, laneIndex) };
  const oldAxis = v.axis, oldRoad = v.road, oldP = v.p, oldDir = v.dir, oldLane = v.lane, oldLaneIndex = v.laneIndex;
  Object.assign(v, next);
  const to = basePose(v);
  Object.assign(v, { axis: oldAxis, road: oldRoad, p: oldP, dir: oldDir, lane: oldLane, laneIndex: oldLaneIndex });
  const delta = THREE.MathUtils.euclideanModulo(to.yaw - from.yaw + Math.PI, Math.PI * 2) - Math.PI;
  v.turn = { t: 0, from, to, next, startYaw: from.yaw, delta };
}

function updateTurn(v, dt) {
  const turn = v.turn; turn.t += dt / 0.85;
  const t = Math.min(1, turn.t), s = t * t * (3 - 2 * t);
  if (t >= 1) {
    Object.assign(v, turn.next); v.turn = null; v.speed = Math.max(2.5, v.speed * 0.65);
    return basePose(v);
  }
  return {
    x: THREE.MathUtils.lerp(turn.from.x, turn.to.x, s),
    z: THREE.MathUtils.lerp(turn.from.z, turn.to.z, s),
    yaw: turn.startYaw + turn.delta * s,
  };
}

function deactivate(v, kind) {
  v.active = false; v.speed = 0; v.turn = null; v.respawnT = 2 + Math.random() * 4;
  exits[kind] = (exits[kind] || 0) + 1;
}

let currentPedestrians = [];
function shouldYield(v) {
  const pose = basePose(v);
  for (const person of currentPedestrians) {
    if (person.type !== 'villager' || person.aiVisible === false) continue;
    const px = person.pos?.x ?? person.group?.position.x;
    const pz = person.pos?.z ?? person.group?.position.z;
    if (!Number.isFinite(px) || !Number.isFinite(pz)) continue;
    const dx = px - pose.x, dz = pz - pose.z;
    const forward = dx * Math.sin(pose.yaw) + dz * Math.cos(pose.yaw);
    const lateral = Math.abs(dx * Math.cos(pose.yaw) - dz * Math.sin(pose.yaw));
    const nearRoad = ALL_ROADS.some(road => Math.abs(px - road) < 11 || Math.abs(pz - road) < 11);
    if (nearRoad && forward > 0 && forward < 13 && lateral < 2.6) return true;
    if (forward > 0 && forward < 2.2 && lateral < 1.8) return true;
  }
  return false;
}

function updateVehicleState(v, dt) {
  if (!v.active) {
    v.respawnT -= dt;
    if (v.respawnT <= 0) applySpawn(v, SPAWN_POINTS[Math.floor(Math.random() * SPAWN_POINTS.length)]);
    return;
  }
  if (v.turn) return;
  let target = shouldYield(v) ? 0 : v.targetSpeed;
  const next = nextIntersection(v);
  const stopDistance = 10.5 + TYPES[v.type].size[2] / 2 + 0.35;
  if (next.distance < stopDistance + 5 && !signalGreen(v.axis)) {
    target = next.distance <= stopDistance ? 0 : Math.min(target, Math.max(0, (next.distance - stopDistance) * 1.5));
  }
  for (const other of vehicles) {
    if (other === v || !other.active || other.turn || other.axis !== v.axis || other.road !== v.road || other.dir !== v.dir || other.laneIndex !== v.laneIndex) continue;
    const gap = (other.p - v.p) * v.dir;
    if (gap > 0 && gap < 7) target = Math.min(target, Math.max(0, (gap - 4.8) * 1.2));
  }
  v.speed += (target - v.speed) * Math.min(1, dt * 3.2);
  v.p += v.speed * v.dir * dt;
  if (next.distance < 0.45 && signalGreen(v.axis) && Math.random() < 0.42) beginTurn(v, next.intersection);
  for (const point of PARKING_POINTS) {
    if (point.axis === v.axis && point.road === v.road && Math.abs(point.p - v.p) < 0.4 && Math.random() < 0.18) {
      deactivate(v, point.kind); return;
    }
  }
  if (Math.abs(v.p) > CITY_LIMIT) {
    if (v.exitAtGate) deactivate(v, 'gate');
    else {
      v.p = Math.sign(v.p) * (CITY_LIMIT - 0.2);
      v.dir *= -1; v.lane = laneOffset(v.dir, v.laneIndex); v.speed = 1.5;
    }
  }
}

// ---- 高架桥（东西向上跨 ±100/±100 与 -100/-100 路口）----
// 桥面 6.5-7.2m；主跨 |x-桥心|<45 为平段，两端 62m 坡道线性升降
const VIADUCTS = [{ x: 100, z: 100 }, { x: -100, z: -100 }];
const VIADUCT_DECK = 7.2, VIADUCT_SPAN = 45, VIADUCT_RAMP = 62;
// 车辆在某位置的桥面高度（仅东西向车辆上桥）；null = 地面
function viaductHeight(x, road) {
  for (const vd of VIADUCTS) {
    if (road !== vd.z) continue;                    // 只有沿 z=±100 东西行驶的车经过桥
    const dx = Math.abs(x - vd.x);
    if (dx < VIADUCT_SPAN) return VIADUCT_DECK;     // 主跨
    if (dx < VIADUCT_SPAN + VIADUCT_RAMP) {
      const t = (dx - VIADUCT_SPAN) / VIADUCT_RAMP; // 坡道 0..1
      return VIADUCT_DECK * (1 - t) + 0.15 * t;
    }
  }
  return null;
}
// 上桥分流：外侧车道（laneIndex=1）的私家车/出租/SUV 上桥，其余走地面
function usesViaduct(v) {
  return v.axis === 'x' && (v.laneIndex === 1) && ['private', 'taxi', 'suv'].includes(v.type);
}

function setInstance(mesh, index, x, y, z, yaw, sx, sy, sz, visible = true) {
  dummy.position.set(x, y, z); dummy.rotation.set(0, yaw, 0); dummy.scale.set(visible ? sx : 0.001, visible ? sy : 0.001, visible ? sz : 0.001);
  dummy.updateMatrix(); mesh.setMatrixAt(index, dummy.matrix);
}

function renderVehicles(dt) {
  vehicles.forEach((v, i) => {
    if (!v.active) {
      setInstance(bodyMesh, i, 0, -10, 0, 0, 1, 1, 1, false);
      setInstance(cabinMesh, i, 0, -10, 0, 0, 1, 1, 1, false);
      setInstance(detailMesh, i, 0, -10, 0, 0, 1, 1, 1, false);
      setInstance(beamMesh, i, 0, -10, 0, 0, 1, 1, 1, false);
      setInstance(headlightPoolMesh, i, 0, -10, 0, 0, 1, 1, 1, false);
      for (let w = 0; w < 4; w++) setInstance(wheelMesh, i * 4 + w, 0, -10, 0, 0, 1, 1, 1, false);
      for (let w = 0; w < 2; w++) setInstance(headlightMesh, i * 2 + w, 0, -10, 0, 0, 1, 1, 1, false);
      return;
    }
    const pose = v.turn ? updateTurn(v, shouldYield(v) ? 0 : dt) : basePose(v);
    const spec = TYPES[v.type], [width, height, length] = spec.size;
    // 高架分流：东西向外侧车道的小车驶上桥面（坡道线性升降）
    let elev = 0;
    if (usesViaduct(v)) {
      const vh = viaductHeight(pose.x, v.road);
      if (vh !== null) elev = vh;
    }
    const baseY = 0.16 + elev;
    setInstance(bodyMesh, i, pose.x, height / 2 + baseY, pose.z, pose.yaw, width, height, length);
    // 座舱：cabin = [宽比例, 高, 长, 前移量]——轿车前置座舱+后备箱，面包车/巴士通长
    const [cw2, ch2, cl2, cf2] = spec.cabin || [width * 0.84, 0.62, 1.9, 0.35];
    const cz = Math.cos(pose.yaw), sz = Math.sin(pose.yaw);
    const cabinOff = length / 2 - cl2 / 2 - cf2;
    setInstance(cabinMesh, i,
      pose.x + cz * cabinOff, height + ch2 / 2 + 0.12 + elev,
      pose.z + sz * cabinOff, pose.yaw, cw2, ch2, cl2);
    let detail = [0.001, 0.001, 0.001], detailY = height + 1;
    if (v.type === 'taxi') detail = [0.6, 0.28, 0.38];
    else if (v.type === 'fire') { detail = [0.35, 0.2, 4.4]; detailY = height + 1.0; }
    else if (v.type === 'ambulance') { detail = [width + 0.04, 0.18, 2.8]; detailY = height * 0.85; }
    else if (v.type === 'bus') { detail = [width + 0.05, 0.1, length * 0.85]; detailY = height * 0.6; }
    else if (v.type === 'truck') { detail = [1.4, 0.7, 2.4]; detailY = height + 0.75; }
    setInstance(detailMesh, i, pose.x, detailY + elev, pose.z, pose.yaw, ...detail);
    const c = Math.cos(pose.yaw), s = Math.sin(pose.yaw);
    let wi = 0;
    for (const lx of [-width / 2 - 0.02, width / 2 + 0.02]) for (const lz of [-length * 0.31, length * 0.31]) {
      const wx = pose.x + lx * c + lz * s, wz = pose.z - lx * s + lz * c;
      dummy.position.set(wx, 0.4 + elev, wz); dummy.rotation.set(0, pose.yaw, Math.PI / 2); dummy.scale.set(1, 1, 1); dummy.updateMatrix(); wheelMesh.setMatrixAt(i * 4 + wi++, dummy.matrix);
    }
    const lightsOn = nightAmount > 0.08;
    let hi = 0;
    for (const lx of [-width * 0.32, width * 0.32]) {
      const lz = length / 2 + 0.04;
      const hx = pose.x + lx * c + lz * s, hz = pose.z - lx * s + lz * c;
      setInstance(headlightMesh, i * 2 + hi++, hx, 0.55 + height * 0.25 + elev, hz, pose.yaw, 0.2, 0.14, 0.08, lightsOn);
    }
    // 车头方向：(sin yaw, cos yaw)。光柱原点贴在大灯高度，向车头前方展开。
    const headY = 0.55 + height * 0.25 + elev;
    setInstance(beamMesh, i,
      pose.x + Math.sin(pose.yaw) * (length / 2), headY,
      pose.z + Math.cos(pose.yaw) * (length / 2),
      pose.yaw, 1, 1, 1, lightsOn,
    );
    // 地面光斑落在车头前方，长轴沿车行方向
    const spotDistance = length / 2 + 4.2;
    const spotLong = 4.2, spotShort = 2.6; // 长轴/短轴，避免与上方 sin 变量 sz 冲突
    const sinY = Math.sin(pose.yaw), cosY = Math.cos(pose.yaw);
    dummy.position.set(
      pose.x + sinY * spotDistance, 0.07 + elev,
      pose.z + cosY * spotDistance,
    );
    // 几何体已预旋转平铺到 XZ（局部 X=长轴，局部 Z=短轴）；
    // 绕 Y 轴转 yaw-PI/2 使长轴指向车行方向。注意 scale 第二分量作用于已归零的 Y，
    // 短轴必须放在第三分量。
    dummy.rotation.set(0, pose.yaw - Math.PI / 2, 0);
    dummy.scale.set(spotLong, 1, spotShort); dummy.updateMatrix();
    headlightPoolMesh.setMatrixAt(i, dummy.matrix);
  });
  for (const mesh of [bodyMesh, cabinMesh, detailMesh, wheelMesh, headlightMesh, beamMesh, headlightPoolMesh]) mesh.instanceMatrix.needsUpdate = true;
}

function updateSignals() {
  signalNodes.forEach((node, i) => {
    const green = signalGreen(node.axis);
    dummy.rotation.set(0, 0, 0); dummy.scale.setScalar(green ? 0.001 : 1); dummy.position.set(node.x, 3.08, node.z); dummy.updateMatrix(); redMesh.setMatrixAt(i, dummy.matrix);
    dummy.scale.setScalar(green ? 1 : 0.001); dummy.position.y = 2.62; dummy.updateMatrix(); greenMesh.setMatrixAt(i, dummy.matrix);
  });
  redMesh.instanceMatrix.needsUpdate = true; greenMesh.instanceMatrix.needsUpdate = true;
}

function updateLighting(dt) {
  nightAmount += (targetNight - nightAmount) * Math.min(1, dt * 3);
  const SL = LIGHT_CFG.street || {}, HL = LIGHT_CFG.headlight || {};
  if (streetBulbMaterial) {
    // 灯泡本体外发光增强，过 bloom 阈值后产生光晕
    streetBulbMaterial.emissiveIntensity = 0.5 + nightAmount * Number(SL.bulbEmissive ?? 3.2);
    streetBulbMaterial.color.setHex(nightAmount > 0.1 ? 0xffe9b8 : 0x77776b);
  }
  for (const light of streetPointLights) {
    light.visible = nightAmount > 0.02;
    light.intensity = nightAmount * Number(SL.pointIntensity ?? 4.0);
  }
  // 体积光柱与地面光斑：夜间淡入，避免白天出现伪光
  if (beamMaterial) beamMaterial.opacity = nightAmount * Number(HL.beamOpacity ?? 0.9);
  if (headlightPoolMaterial) headlightPoolMaterial.opacity = nightAmount * Number(HL.poolOpacity ?? 0.5);
  if (glowPoolMaterial) {
    glowPoolMaterial.opacity = nightAmount * Number(SL.poolOpacity ?? 0.30);
  }
}

export function buildTraffic(scene) {
  const group = new THREE.Group(); group.name = 'modernTraffic';
  buildMarkings(group); buildSignals(group); buildRoadSigns(group); buildStreetLights(group); buildVehicles(group); scene.add(group);
  updateSignals(); renderVehicles(0);
}

export function updateTraffic(dt, pedestrians = [], night = 0) {
  if (!bodyMesh) return;
  currentPedestrians = pedestrians;
  targetNight = night;
  trafficTime += dt; updateSignals(); updateLighting(dt);
  // 车流潮汐：夜间只保留 35% 车辆在路（傍晚 70%、白天 100%），多余的休眠
  const ratio = 1 - night * 0.65;
  const allowed = Math.round(vehicles.length * ratio);
  let activeSeen = 0;
  for (const v of vehicles) {
    if (v.active) {
      activeSeen++;
      if (activeSeen > allowed && !v.turn) { sleepVehicle(v); continue; }
    }
    updateVehicleState(v, dt);
  }
  renderVehicles(dt);
}

function sleepVehicle(v) {
  v.active = false; v.speed = 0; v.turn = null; v.respawnT = 6 + Math.random() * 10;
}

export function trafficStats() {
  return {
    vehicles: vehicles.length,
    active: vehicles.filter(v => v.active).length,
    moving: vehicles.filter(v => v.active && v.speed > 0.3).length,
    turning: vehicles.filter(v => v.turn).length,
    exits: { ...exits }, phase: trafficTime % 16,
  };
}
