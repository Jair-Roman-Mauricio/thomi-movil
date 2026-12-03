// Aula holográfica de THOMY.
// La diapositiva es DOM (proyectada en la pared) y el profesor es un holograma three.js en un
// canvas transparente encima. Flutter manda órdenes con window.classroom.cmd({...}) y recibe
// eventos por el canal JavaScript "Thomy".
import * as THREE from 'three';
import { GLTFLoader } from './vendor/loaders/GLTFLoader.js';

const ACCENT = new THREE.Color('#1f6bff');
const MODEL_URL = 'models/jaime_farfan.glb';
// El pie apoyado del clip "walk" retrocede 0,40 m/s a velocidad normal: el cuerpo avanza lo mismo
// que retrocede el pie (× timeScale), así no patina.
const STRIDE_SPEED = 0.40;
const WALK_SPEED = 0.6;
const LOOP_CLIPS = ['idle', 'talk_a', 'talk_b', 'walk', 'listen', 'think', 'point_R', 'point_L'];

// ------------------------------------------------------------------ puente con Flutter
// flutter_inappwebview expone callHandler cuando dispara 'flutterInAppWebViewPlatformReady';
// lo que se envíe antes queda en cola.
const bridge = {
  queue: [],
  ready: !!(window.flutter_inappwebview && window.flutter_inappwebview.callHandler),
  send(type, data = {}) {
    const msg = JSON.stringify({ type, ...data });
    if (this.ready) window.flutter_inappwebview.callHandler('thomy', msg);
    else if (window.Thomy && window.Thomy.postMessage) window.Thomy.postMessage(msg);
    else { this.queue.push(msg); console.log('[thomy]', msg); }
  },
};
window.addEventListener('flutterInAppWebViewPlatformReady', () => {
  bridge.ready = true;
  bridge.queue.splice(0).forEach((m) => window.flutter_inappwebview.callHandler('thomy', m));
});
window.addEventListener('error', (e) => bridge.send('error', { message: String(e.message) }));

// ------------------------------------------------------------------ escena
const canvas = document.getElementById('escena');
const renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.setClearColor(0x000000, 0);

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(24, 1, 0.1, 60);
camera.position.set(0, 1.08, 7.2);
camera.lookAt(0, 1.0, 0);
scene.add(new THREE.HemisphereLight(0xffffff, 0xcfdcff, 2.4));
const keyLight = new THREE.DirectionalLight(0xffffff, 1.2);
keyLight.position.set(-2, 4, 5);
scene.add(keyLight);

const clock = new THREE.Clock();
const uniforms = {
  uTime: { value: 0 },
  uReveal: { value: -0.2 }, // altura (m) hasta la que el holograma está materializado
  uTint: { value: ACCENT.clone() },
  uFlicker: { value: 1 },
  uGlitch: { value: 0 },
};

function hologramMaterial(map) {
  const mat = new THREE.MeshStandardMaterial({
    map,
    emissiveMap: map,
    emissive: new THREE.Color(0xffffff),
    emissiveIntensity: 0.55,
    roughness: 0.85,
    metalness: 0,
    transparent: true,
    side: THREE.FrontSide,
  });
  mat.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, uniforms);
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nuniform float uTime;\nuniform float uGlitch;\nvarying float vHoloY;')
      .replace('#include <project_vertex>', `
        vec4 holoWorld = modelMatrix * vec4(transformed, 1.0);
        float band = step(abs(fract(holoWorld.y * 2.3 + uTime * 0.7) - 0.5), 0.018);
        transformed.x += uGlitch * band * 0.035;
        vHoloY = holoWorld.y;
        #include <project_vertex>`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', '#include <common>\nuniform float uTime;\nuniform float uReveal;\nuniform vec3 uTint;\nuniform float uFlicker;\nvarying float vHoloY;')
      .replace('#include <clipping_planes_fragment>', `
        if (vHoloY > uReveal) discard;
        #include <clipping_planes_fragment>`)
      .replace('#include <dithering_fragment>', `
        float rim = 1.0 - abs(dot(normalize(normal), normalize(vViewPosition)));
        rim = pow(rim, 2.4);
        float scan = 0.9 + 0.1 * sin(vHoloY * 380.0 - uTime * 7.0);
        float sweep = smoothstep(0.0, 0.06, fract(vHoloY * 0.35 - uTime * 0.22)) * (1.0 - smoothstep(0.06, 0.12, fract(vHoloY * 0.35 - uTime * 0.22)));
        float edge = smoothstep(uReveal - 0.06, uReveal, vHoloY);
        vec3 holo = mix(gl_FragColor.rgb, uTint, 0.18) * scan;
        holo += uTint * (rim * 0.9 + sweep * 0.25 + edge * 1.6);
        gl_FragColor.rgb = holo;
        gl_FragColor.a = clamp((0.86 + rim * 0.14) * uFlicker + edge, 0.0, 1.0);
        #include <dithering_fragment>`);
  };
  return mat;
}

// Base del proyector: anillo luminoso, cono de luz y sombra de contacto
function projectorBase() {
  const g = new THREE.Group();
  const ringMat = new THREE.ShaderMaterial({
    transparent: true, depthWrite: false,
    uniforms: { uTime: uniforms.uTime, uTint: uniforms.uTint },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
    fragmentShader: `uniform float uTime; uniform vec3 uTint; varying vec2 vUv;
      void main(){ float r = length(vUv - 0.5) * 2.0;
        float ring = smoothstep(0.80, 0.90, r) * (1.0 - smoothstep(0.92, 1.0, r));
        float inner = smoothstep(0.55, 0.6, r) * (1.0 - smoothstep(0.6, 0.65, r)) * (0.5 + 0.5 * sin(uTime * 3.0));
        float shadow = (1.0 - smoothstep(0.0, 0.75, r)) * 0.22;
        vec3 col = mix(vec3(0.05,0.07,0.12), uTint, step(0.01, ring + inner));
        gl_FragColor = vec4(col, ring * 0.9 + inner * 0.5 + shadow); }`,
  });
  const ring = new THREE.Mesh(new THREE.PlaneGeometry(1.25, 1.25), ringMat);
  ring.rotation.x = -Math.PI / 2;
  ring.position.y = 0.004;
  g.add(ring);
  const coneMat = new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, side: THREE.DoubleSide,
    uniforms: { uTime: uniforms.uTime, uTint: uniforms.uTint, uStrength: { value: 1 } },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
    fragmentShader: `uniform float uTime; uniform vec3 uTint; uniform float uStrength; varying vec2 vUv;
      void main(){ float a = pow(1.0 - vUv.y, 2.2) * 0.16 * uStrength;
        a *= 0.75 + 0.25 * sin(vUv.x * 60.0 + uTime * 2.0);
        gl_FragColor = vec4(uTint, a); }`,
  });
  const cone = new THREE.Mesh(new THREE.CylinderGeometry(0.42, 0.58, 2.1, 48, 1, true), coneMat);
  cone.position.y = 1.05;
  g.add(cone);
  g.userData.cone = coneMat;
  return g;
}

// ------------------------------------------------------------------ utilidades de huesos
const _v1 = new THREE.Vector3(), _v2 = new THREE.Vector3(), _v3 = new THREE.Vector3();
const _aimS = new THREE.Vector3(), _aimT = new THREE.Vector3();
const _q1 = new THREE.Quaternion(), _q2 = new THREE.Quaternion(), _q3 = new THREE.Quaternion();
const IDENTITY = new THREE.Quaternion();

/** Gira `bone` (en mundo) para que la dirección hueso→hijo apunte a `target`. */
function aimBone(bone, child, target, weight, maxAngle = Math.PI) {
  const pos = bone.getWorldPosition(_v1);
  const cur = child.getWorldPosition(_v2).sub(pos).normalize();
  const des = _v3.copy(target).sub(pos).normalize();
  const angle = cur.angleTo(des);
  const delta = _q1.setFromUnitVectors(cur, des);
  if (angle > maxAngle) delta.slerp(IDENTITY, 1 - maxAngle / angle);
  delta.slerp(IDENTITY, 1 - weight);
  const world = bone.getWorldQuaternion(_q2);
  const parent = bone.parent.getWorldQuaternion(_q3).invert();
  bone.quaternion.copy(parent.multiply(delta.multiply(world)));
  bone.updateMatrixWorld(true);
}

function damp(a, b, lambda, dt) { return THREE.MathUtils.damp(a, b, lambda, dt); }
function angleDamp(a, b, lambda, dt) {
  let d = b - a;
  while (d > Math.PI) d -= Math.PI * 2;
  while (d < -Math.PI) d += Math.PI * 2;
  return a + d * (1 - Math.exp(-lambda * dt));
}

// ------------------------------------------------------------------ visemas (lip-sync)
// Cada carácter produce una forma de boca: [jawOpen, mouthWide, mouthRound]
const VISEME = {
  a: [0.85, 0.25, 0], á: [0.9, 0.25, 0],
  e: [0.45, 0.7, 0], é: [0.5, 0.7, 0],
  i: [0.28, 0.85, 0], í: [0.3, 0.85, 0], y: [0.25, 0.7, 0],
  o: [0.55, 0, 0.8], ó: [0.6, 0, 0.85],
  u: [0.3, 0, 1], ú: [0.32, 0, 1],
  m: [0, 0, 0], b: [0, 0, 0.1], p: [0, 0, 0.1],
  f: [0.12, 0.3, 0], v: [0.12, 0.3, 0],
  l: [0.3, 0.2, 0], r: [0.28, 0.2, 0], n: [0.2, 0.15, 0], s: [0.15, 0.45, 0], z: [0.15, 0.4, 0],
  c: [0.25, 0.3, 0], k: [0.3, 0.2, 0], g: [0.3, 0.1, 0], j: [0.3, 0.1, 0.1], t: [0.2, 0.3, 0], d: [0.22, 0.25, 0],
};

class Mouth {
  constructor() { this.keys = []; this.jaw = 0; this.wide = 0; this.round = 0; this.energy = 0; }
  clear() { this.keys = []; }
  /** Línea de tiempo exacta por carácter (alineación de ElevenLabs), tiempos en ms desde ahora. */
  timeline(chars, starts, durs, offsetMs = 0) {
    const t0 = performance.now() + offsetMs;
    this.keys = chars.map((c, i) => ({ t: t0 + starts[i], d: Math.max(40, durs[i]), shape: VISEME[c.toLowerCase()] || null }));
  }
  /** Palabra suelta (voz local): se reparte su duración entre sus letras. */
  word(text, durMs) {
    const letters = [...text.toLowerCase()].filter((c) => /[a-záéíóúñü]/.test(c));
    if (!letters.length) return;
    const now = performance.now();
    const step = durMs / letters.length;
    this.keys = this.keys.filter((k) => k.t + k.d > now);
    letters.forEach((c, i) => this.keys.push({ t: now + i * step, d: step, shape: VISEME[c] || [0.25, 0.15, 0] }));
  }
  update(dt) {
    const now = performance.now();
    let target = [0, 0, 0];
    for (const k of this.keys) {
      if (now >= k.t && now < k.t + k.d && k.shape) { target = k.shape; break; }
    }
    if (this.keys.length && now > this.keys[this.keys.length - 1].t + this.keys[this.keys.length - 1].d + 200) this.keys = [];
    this.jaw = damp(this.jaw, target[0], 22, dt);
    this.wide = damp(this.wide, target[1], 18, dt);
    this.round = damp(this.round, target[2], 18, dt);
    this.energy = damp(this.energy, target[0] + target[1] * 0.3, 6, dt);
  }
  get speaking() { return this.keys.length > 0; }
}

// ------------------------------------------------------------------ profesor
class Profesor {
  constructor(gltf) {
    this.root = new THREE.Group();
    this.model = gltf.scene;
    this.root.add(this.model);
    this.bones = {};
    this.model.traverse((o) => {
      if (o.isSkinnedMesh) {
        this.mesh = o;
        o.material = hologramMaterial(o.material.map);
        o.frustumCulled = false;
      }
      if (o.isBone) {
        this.bones[o.name] = o;
        o.userData.rest = o.quaternion.clone();
      }
    });
    this.base = projectorBase();
    this.root.add(this.base);

    this.morph = this.mesh.morphTargetDictionary || {};
    this.mouth = new Mouth();
    this.mixer = new THREE.AnimationMixer(this.model);
    this.actions = {};
    for (const clip of gltf.animations) {
      const a = this.mixer.clipAction(clip);
      if (!LOOP_CLIPS.includes(clip.name)) { a.setLoop(THREE.LoopOnce, 1); a.clampWhenFinished = true; }
      this.actions[clip.name] = a;
    }
    this.mixer.addEventListener('finished', (e) => this._onFinished(e.action));

    // Dirección "adelante" de la cabeza en su espacio local, para poder orientarla a voluntad
    this.model.updateMatrixWorld(true);
    this.headFwd = new THREE.Vector3(0, 0, 1).applyQuaternion(this.bones.head.getWorldQuaternion(new THREE.Quaternion()).invert());

    this.state = 'idle';
    this.current = null;
    this.gestureAction = null;
    this.walk = null;
    this.facing = 0;
    this.facingTarget = 0;
    this.aim = { side: null, target: new THREE.Vector3(), w: 0, wTarget: 0 };
    this.look = { target: new THREE.Vector3(0, 1.6, 8), w: 0.8, glanceUntil: 0 };
    this.studentEyes = new THREE.Vector3();
    this.eyes = { x: 0, target: 0, next: 0 };
    this.blink = { next: performance.now() + 2000, t: -1 };
    this.brow = 0;
    this.talkSwitchAt = 0;
    this.play('idle', 0);
  }

  play(name, fade = 0.45) {
    const next = this.actions[name];
    if (!next || this.current === next) return;
    next.reset().setEffectiveWeight(1).fadeIn(fade).play();
    if (this.current && !this.gestureAction) this.current.fadeOut(fade);
    this.current = next;
  }

  setState(state) {
    this.state = state;
    if (this.walk || this.gestureAction) return;
    this._playStateClip();
  }

  _playStateClip() {
    const clip = { idle: 'idle', talking: Math.random() < 0.5 ? 'talk_a' : 'talk_b', listening: 'listen', thinking: 'think' }[this.state] || 'idle';
    this.play(clip);
    this.talkSwitchAt = performance.now() + 2600 + Math.random() * 2600;
  }

  gesture(name) {
    const a = this.actions[name];
    if (!a || this.walk) return false;
    if (this.gestureAction) this.gestureAction.fadeOut(0.2);
    a.reset().setEffectiveWeight(1).fadeIn(0.3).play();
    if (this.current) this.current.fadeOut(0.3);
    this.gestureAction = a;
    return true;
  }

  _onFinished(action) {
    if (action !== this.gestureAction) return;
    action.fadeOut(0.45);
    this.gestureAction = null;
    this.current = null;
    if (this.walk) this.play('walk', 0.45);
    else if (this.aim.side) this.play(this.aim.side === 'R' ? 'point_R' : 'point_L', 0.45);
    else this._playStateClip();
  }

  walkTo(x, done) {
    const from = this.root.position.x;
    if (Math.abs(x - from) < 0.08) { done && done(); return; }
    this.releaseAim();
    if (this.gestureAction) { this.gestureAction.fadeOut(0.2); this.gestureAction = null; }
    this.walk = { x, done };
    this.facingTarget = x > from ? Math.PI / 2 : -Math.PI / 2;
    this.actions.walk.timeScale = 1;
    this.play('walk', 0.35);
  }

  pointAt(worldTarget, side) {
    this.aim.side = side;
    this.aim.target.copy(worldTarget);
    this.aim.wTarget = 1;
    this.look.target.copy(worldTarget);
    this.look.glanceUntil = performance.now() + 2600;
    this.facingTarget = side === 'R' ? -0.55 : 0.55; // gira el torso hacia la pantalla
    this.play(side === 'R' ? 'point_R' : 'point_L', 0.4);
  }

  /**
   * Hacia dónde estirar el brazo. El objetivo está en la pared de la proyección, detrás del profesor:
   * apuntar ahí directo hace que el brazo se vaya hacia atrás y se vea doblado, o que la mano
   * caiga encima del elemento cuando está cerca. Se apunta en el plano del cuerpo (de costado) y,
   * si el brazo estirado alcanzaría el elemento, se inclina hacia la cámara para que la mano
   * quede justo antes del borde, con el brazo recto.
   */
  _reachTarget(side) {
    const b = (n) => this.bones[`${n}_${side}`];
    const S = b('upperarm').getWorldPosition(_aimS);
    if (!this.armLen) this.armLen = {};
    if (!this.armLen[side]) {
      const p = (n) => b(n).getWorldPosition(new THREE.Vector3());
      this.armLen[side] = p('upperarm').distanceTo(p('forearm')) + p('forearm').distanceTo(p('hand')) + p('hand').distanceTo(p('middle_03'));
    }
    const T = _aimT.copy(this.aim.target);
    T.z = S.z;
    const d = Math.hypot(T.x - S.x, T.y - S.y);
    const want = this.armLen[side] / 0.9; // la mano se queda al 90 % del camino al borde
    if (d < want) T.z += Math.sign(camera.position.z - S.z) * Math.sqrt(want * want - d * d);
    return T;
  }

  releaseAim() {
    if (!this.aim.side) return;
    this.aim.wTarget = 0;
    this.aim.releasing = true;
    // Si ya va caminando, no tocar hacia dónde mira ni su animación: seguiría avanzando de costado
    if (this.walk) return;
    this.facingTarget = 0;
    this._playStateClip();
  }

  /// Avanza exactamente lo que retrocede el pie apoyado: el cuerpo no puede patinar aunque baje
  /// la velocidad de cuadros (emulador cargado) o cambie el ritmo del paso.
  _stepFromFeet(dt) {
    const w = this.walk;
    const fl = this.root.worldToLocal(this.bones.foot_L.getWorldPosition(_v1));
    const fr = this.root.worldToLocal(this.bones.foot_R.getWorldPosition(_v2));
    const planted = fl.y < fr.y ? 'L' : 'R';
    const z = planted === 'L' ? fl.z : fr.z;
    if (w.planted === planted && w.footZ !== undefined && dt > 0) {
      // El frente del modelo es +Z: el pie apoyado retrocede (z baja) mientras el cuerpo avanza.
      // La velocidad se promedia para que el avance sea continuo y no a impulsos en el cambio de pie.
      const v = THREE.MathUtils.clamp((w.footZ - z) / dt, 0, 2);
      w.speed = damp(w.speed ?? v, v, 3, dt);
    }
    this.root.position.x += w.dir * (w.speed ?? 0) * w.aligned * dt;
    w.planted = planted;
    w.footZ = z;
    if (Math.sign(w.x - this.root.position.x) !== w.dir) {
      this.root.position.x = w.x;
      this.walk = null;
      this.facingTarget = 0;
      this._playStateClip();
      w.done && setTimeout(w.done, 250);
    }
  }

  glance(worldTarget, ms = 1400) {
    this.look.target.copy(worldTarget);
    this.look.glanceUntil = performance.now() + ms;
  }

  update(dt, time) {
    // Desplazamiento al caminar
    if (this.walk) {
      const p = this.root.position;
      const dir = Math.sign(this.walk.x - p.x);
      // Primero gira hacia donde va; solo avanza cuando ya está de cara a esa dirección
      // (si avanzara mientras gira, los pies patinarían de costado)
      let off = this.facingTarget - this.facing;
      while (off > Math.PI) off -= Math.PI * 2;
      while (off < -Math.PI) off += Math.PI * 2;
      const aligned = THREE.MathUtils.clamp(1 - Math.abs(off) / 0.7, 0, 1);
      // Arranca y frena suave en el último medio metro
      const ease = Math.min(1, 0.35 + Math.abs(this.walk.x - p.x) / 0.5);
      this.walk.aligned = aligned;
      this.walk.dir = dir;
      this.actions.walk.timeScale = (WALK_SPEED / STRIDE_SPEED) * Math.max(0.45, aligned * ease);
      // Mientras camina, la animación de caminar siempre es la activa
      if (this.current !== this.actions.walk && !this.gestureAction) this.play('walk', 0.25);
    } else if (this.state === 'talking' && !this.gestureAction && !this.aim.side && performance.now() > this.talkSwitchAt) {
      this._playStateClip();
    }
    this.facing = angleDamp(this.facing, this.facingTarget, 6, dt);
    this.root.rotation.y = this.facing;
    this.base.rotation.y = -this.facing;

    this.mixer.update(dt);
    this.model.updateMatrixWorld(true);
    if (this.walk) this._stepFromFeet(dt);

    // Brazo que señala: IK de dos huesos (brazo recto hacia el objetivo)
    this.aim.w = damp(this.aim.w, this.aim.wTarget, 7, dt);
    if (this.aim.side && this.aim.w > 0.01) {
      const s = this.aim.side;
      const b = (n) => this.bones[`${n}_${s}`];
      const T = this._reachTarget(s);
      aimBone(b('upperarm'), b('forearm'), T, this.aim.w);
      aimBone(b('forearm'), b('hand'), T, this.aim.w);
      // Muñeca recta: la mano sigue la línea del antebrazo (sin esto cae doblada)
      aimBone(b('hand'), b('middle_01'), T, this.aim.w, 1.2);
      // Señala con la mano abierta y los dedos juntos, como un profesor frente a la proyección.
      // Los dedos del modelo están casi fundidos: doblarlos en puño los deforma en una garra.
      for (const f of ['index', 'middle', 'ring', 'pinky']) {
        aimBone(b(`${f}_01`), b(`${f}_02`), T, this.aim.w);
        aimBone(b(`${f}_02`), b(`${f}_03`), T, this.aim.w);
      }
    } else if (this.aim.releasing && this.aim.w <= 0.01) {
      this.aim.side = null;
      this.aim.releasing = false;
    }

    // Mirada: la cabeza busca al estudiante (cámara) o lo que se señala
    const now = performance.now();
    let lookTarget = now < this.look.glanceUntil || this.aim.side ? this.look.target : this.studentEyes.set(camera.position.x, camera.position.y + 0.3, camera.position.z);
    // Al caminar mira hacia donde va, apenas girado hacia el estudiante
    if (this.walk) {
      const p = this.root.position;
      lookTarget = this.studentEyes.set(p.x + Math.sign(this.walk.x - p.x) * 3, 1.55, p.z + 1.2);
    }
    const head = this.bones.head;
    const headPos = head.getWorldPosition(new THREE.Vector3());
    const cur = this.headFwd.clone().applyQuaternion(head.getWorldQuaternion(new THREE.Quaternion()));
    const tip = headPos.clone().add(cur);
    const fakeChild = { getWorldPosition: (v) => v.copy(tip) };
    aimBone(head, fakeChild, lookTarget, this.walk ? 0.35 : 0.7, 0.6);

    // Ojos: sacadas pequeñas y mirada hacia el lado de lo señalado
    if (now > this.eyes.next) {
      this.eyes.target = this.aim.side ? (this.aim.side === 'R' ? -0.7 : 0.7) : (Math.random() - 0.5) * 0.8;
      this.eyes.next = now + 700 + Math.random() * 2200;
    }
    this.eyes.x = damp(this.eyes.x, this.eyes.target, 25, dt);

    // Parpadeo
    let blink = 0;
    if (now > this.blink.next) { this.blink.t = now; this.blink.next = now + 1800 + Math.random() * 3800 + (Math.random() < 0.15 ? -1500 : 0); }
    if (this.blink.t > 0) {
      const k = (now - this.blink.t) / 150;
      blink = k < 0.4 ? k / 0.4 : k < 1 ? 1 - (k - 0.4) / 0.6 : 0;
    }

    this.mouth.update(dt);
    this.brow = damp(this.brow, this.mouth.energy > 0.5 ? 0.6 : 0, 4, dt);
    const m = this.mesh.morphTargetInfluences;
    const set = (name, v) => { const i = this.morph[name]; if (i !== undefined) m[i] = v; };
    set('jawOpen', this.mouth.jaw);
    set('mouthWide', this.mouth.wide);
    set('mouthRound', this.mouth.round);
    set('blink', blink);
    set('lookLeft', Math.max(0, this.eyes.x));
    set('lookRight', Math.max(0, -this.eyes.x));
    set('browUp', this.brow);

    // Micro-movimiento al hablar: la cabeza acompaña la energía de la voz
    if (this.mouth.speaking) {
      head.rotateX(-this.mouth.energy * 0.05 * Math.sin(time * 9));
      head.updateMatrixWorld(true);
    }
    this.base.userData.cone.uniforms.uStrength.value = 0.8 + this.mouth.energy * 0.6;
  }
}

// ------------------------------------------------------------------ diapositivas
const lamina = document.getElementById('lamina');
const proyeccion = document.getElementById('proyeccion');
let deck = null;
let slideIndex = -1;

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const rich = (s) => esc(s).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>');

function highlightSql(line) {
  return esc(line)
    .replace(/\b(SELECT|FROM|JOIN|ON|WHERE|AND|OR|GROUP BY|ORDER BY|AS|INSERT|INTO|VALUES|UPDATE|SET)\b/g, '<span class="kw">$1</span>')
    .replace(/('[^']*')/g, '<span class="st">$1</span>')
    .replace(/\b(\d+)\b/g, '<span class="nm">$1</span>');
}

function renderSlide(s, i, total) {
  const head = `<h2 class="titulo">${rich(s.titulo)}</h2>`;
  const pie = `<footer class="pie"><span>${esc(deck.curso)}</span><span>${i + 1} de ${total}</span></footer>`;
  let body = '';
  if (s.layout === 'portada') {
    return `<div class="contenido portada"><div class="marca">T</div>${head}<p class="subtitulo">${esc(s.subtitulo || '')}</p></div>${pie}`;
  }
  if (s.layout === 'vinetas') {
    body = `<ul class="vinetas">${s.items.map((it, n) => `<li data-el="${it.id}"><span class="n" aria-hidden="true"></span><span>${rich(it.texto)}</span></li>`).join('')}</ul>`;
  } else if (s.layout === 'codigo') {
    const lines = s.codigo.split('\n');
    const owner = {};
    (s.resaltados || []).forEach((r) => r.lineas.forEach((l) => { owner[l] = r.id; }));
    body = `<pre class="codigo">${lines.map((l, n) => `<span class="ln" ${owner[n + 1] ? `data-el="${owner[n + 1]}"` : ''}>${highlightSql(l)}</span>`).join('')}</pre>`;
  } else if (s.layout === 'tabla') {
    body = `<table class="tabla"><thead><tr>${s.columnas.map((c) => `<th>${esc(c)}</th>`).join('')}</tr></thead><tbody>${s.filas.map((f) => `<tr data-el="${f.id}">${f.celdas.map((c) => `<td>${esc(c)}</td>`).join('')}</tr>`).join('')}</tbody></table>`;
  } else if (s.layout === 'diagrama') {
    const H = 56.25 * 0.62; // proporción aproximada del área del diagrama
    const pos = Object.fromEntries(s.nodos.map((n) => [n.id, [n.x, (n.y / 100) * H]]));
    const edges = s.aristas.map((a) => {
      const [x1, y1] = pos[a.de], [x2, y2] = pos[a.a];
      const mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
      const d = Math.abs(y1 - y2) < 1 ? `M${x1} ${y1} L${x2} ${y2}` : `M${x1} ${y1} C${x1} ${my}, ${x2} ${my}, ${x2} ${y2}`;
      const label = a.etiqueta ? `<text class="etq" x="${mx}" y="${my - 1}">${esc(a.etiqueta)}</text>` : '';
      return `<path class="${a.flujo ? 'flujo' : ''}" d="${d}"/>${label}`;
    }).join('');
    body = `<div class="diagrama"><svg viewBox="0 0 100 ${H}" preserveAspectRatio="none">${edges}</svg>${s.nodos.map((n) => `<div class="nodo" data-el="${n.id}" style="left:${n.x}%;top:${n.y}%"><h4>${esc(n.titulo)}</h4>${n.detalle ? `<p>${esc(n.detalle)}</p>` : ''}</div>`).join('')}</div>`;
  }
  return `<div class="contenido">${head}${body}</div>${pie}`;
}

function showSlide(i) {
  if (!deck) return;
  i = Math.max(0, Math.min(deck.slides.length - 1, i));
  zoomOut();
  clearPointer();
  slideIndex = i;
  lamina.removeAttribute('data-cambio');
  void lamina.offsetWidth;
  lamina.setAttribute('data-cambio', '');
  lamina.innerHTML = renderSlide(deck.slides[i], i, deck.slides.length);
  bridge.send('slide', { index: i, id: deck.slides[i].id });
}

function elementFor(id) { return id ? lamina.querySelector(`[data-el="${CSS.escape(id)}"]`) : null; }

function clearPointer() {
  lamina.querySelectorAll('.senalado').forEach((e) => e.classList.remove('senalado'));
  lamina.removeAttribute('data-foco');
}

let zoomed = null;
function zoomTo(id) {
  const els = [...lamina.querySelectorAll(`[data-el="${CSS.escape(id)}"]`)];
  if (!els.length) return false;
  const lr = proyeccion.getBoundingClientRect();
  const rs = els.map((e) => e.getBoundingClientRect());
  const er = { left: Math.min(...rs.map((r) => r.left)), top: Math.min(...rs.map((r) => r.top)), right: Math.max(...rs.map((r) => r.right)), bottom: Math.max(...rs.map((r) => r.bottom)) };
  er.width = er.right - er.left;
  er.height = er.bottom - er.top;
  const cx = (er.left + er.width / 2 - lr.left) / lr.width;
  const cy = (er.top + er.height / 2 - lr.top) / lr.height;
  const scale = Math.min(2.2, 0.62 / Math.max(er.width / lr.width, er.height / lr.height));
  lamina.style.transformOrigin = `${cx * 100}% ${cy * 100}%`;
  lamina.style.transform = `scale(${Math.max(1.25, scale)})`;
  clearPointer();
  els.forEach((e) => e.classList.add('senalado'));
  lamina.setAttribute('data-foco', '');
  zoomed = id;
  return true;
}
function zoomOut() {
  lamina.style.transform = '';
  zoomed = null;
  lamina.removeAttribute('data-foco');
}

// ------------------------------------------------------------------ espacio pantalla <-> mundo
const raycaster = new THREE.Raycaster();
const planeWall = new THREE.Plane(new THREE.Vector3(0, 0, 1), 0.9); // pared en z = -0.9
const planeStage = new THREE.Plane(new THREE.Vector3(0, 0, 1), 0); // escenario en z = 0

function screenToWorld(px, py, plane) {
  const ndc = new THREE.Vector2((px / window.innerWidth) * 2 - 1, -(py / window.innerHeight) * 2 + 1);
  raycaster.setFromCamera(ndc, camera);
  return raycaster.ray.intersectPlane(plane, new THREE.Vector3());
}

function elementWorld(el) {
  const r = el.getBoundingClientRect();
  return screenToWorld(r.left + r.width / 2, r.top + r.height / 2, planeWall);
}

// Punto del borde del elemento que da hacia el profesor: apunta ahí, no al centro, para que
// la mano no se meta sobre el contenido.
function elementEdgeWorld(el, profX) {
  const r = el.getBoundingClientRect();
  const center = screenToWorld(r.left + r.width / 2, r.top + r.height / 2, planeWall);
  const px = center.x < profX ? r.right : r.left;
  return screenToWorld(px, r.top + r.height / 2, planeWall);
}

function stageX(px) { return screenToWorld(px, window.innerHeight * 0.8, planeStage).x; }

// Puntos de parada del profesor: a la derecha de la proyección (casa) o junto a un elemento
function homeX() {
  const r = proyeccion.getBoundingClientRect();
  return stageX(r.right + (window.innerWidth - r.right) * 0.5);
}
// Elige dónde pararse: sin tapar otros elementos, cerca de lo que señala y caminando poco.
function standBeside(el) {
  const r = el.getBoundingClientRect();
  const lr = proyeccion.getBoundingClientRect();
  const W = window.innerWidth;
  const half = W * 0.055; // medio ancho del cuerpo en pantalla
  const others = [...lamina.querySelectorAll('[data-el]')].filter((o) => o !== el).map((o) => o.getBoundingClientRect());
  const curX = profesor.root.position.x;
  // Distancia que necesita para señalar con el brazo recto sin que la mano llegue encima del
  // elemento: largo del brazo (con margen) más el hombro, que está a ~0,2 m del centro del cuerpo.
  const arm = profesor.armLen ? Math.max(...Object.values(profesor.armLen)) : 0.75;
  const reach = arm / 0.9 + 0.2;
  const candidates = [
    ...[1.6, 2.6, 3.4].flatMap((k) => [r.left - half * k, r.right + half * k]),
    lr.left + half * 0.6, (r.left + r.right) / 2, lr.right + (W - lr.right) * 0.5,
  ].map((px) => Math.min(Math.max(px, half), W - half));
  let best = null;
  for (const px of candidates) {
    const covers = (a) => px + half > a.left && px - half < a.right;
    // Si el borde del elemento queda al alcance de la mano, el brazo tendría que doblarse o taparlo
    const edge = px < r.left ? r.left : px > r.right ? r.right : null;
    const short = edge === null ? 0 : Math.max(0, reach - Math.abs(stageX(px) - stageX(edge)));
    const score = (covers(r) ? 6 : 0) + others.filter(covers).length * 4 + short * 10
      + Math.abs(px - (r.left + r.right) / 2) / W * 3 + Math.abs(stageX(px) - curX) * 0.4;
    if (!best || score < best.score) best = { px, score };
  }
  return stageX(best.px);
}

// ------------------------------------------------------------------ haz de luz al señalar

// ------------------------------------------------------------------ órdenes
let profesor = null;
let pointTimer = null;

const ops = {
  deck({ deck: d }) { deck = d; showSlide(0); },
  goto({ index, gesture = true }) {
    if (!deck) return;
    const go = () => showSlide(index);
    if (gesture && profesor && index > slideIndex && profesor.gesture('swipe')) setTimeout(go, 520);
    else go();
  },
  next() { ops.goto({ index: slideIndex + 1 }); },
  prev() { ops.goto({ index: slideIndex - 1, gesture: false }); },
  point({ el: id, hold = 3200 }) {
    const el = elementFor(id);
    if (!el || !profesor) return;
    clearTimeout(pointTimer);
    clearPointer();
    lamina.querySelectorAll(`[data-el="${CSS.escape(id)}"]`).forEach((e) => e.classList.add('senalado'));
    const go = () => {
      const target = elementEdgeWorld(el, profesor.root.position.x);
      const side = target.x < profesor.root.position.x ? 'R' : 'L';
      profesor.pointAt(target, side);
      pointTimer = setTimeout(() => { profesor.releaseAim(); }, hold);
    };
    profesor.walkTo(standBeside(el), go);
  },
  zoom({ el: id }) {
    if (!profesor) return;
    profesor.gesture('zoom');
    setTimeout(() => zoomTo(id), 450);
    const el = elementFor(id);
    if (el) profesor.glance(elementWorld(el), 1800);
  },
  zoomOut() { zoomOut(); clearPointer(); },
  walk({ to }) {
    if (!profesor) return;
    const r = proyeccion.getBoundingClientRect();
    const x = to === 'home' ? homeX()
      : to === 'left' ? stageX(r.left + r.width * 0.12)
      : to === 'center' ? stageX(r.left + r.width * 0.5)
      : to === 'right' ? homeX()
      : elementFor(to) ? standBeside(elementFor(to)) : homeX();
    clearTimeout(pointTimer);
    clearPointer();
    profesor.walkTo(x);
  },
  gesture({ name }) { profesor && profesor.gesture(name); },
  state({ value }) { profesor && profesor.setState(value); if (value !== 'talking' && profesor) profesor.mouth.clear(); },
  word({ text, dur }) { profesor && profesor.mouth.word(text, dur); },
  timeline({ chars, starts, durs, offset = 0 }) { profesor && profesor.mouth.timeline(chars, starts, durs, offset); },
  mouthStop() { profesor && profesor.mouth.clear(); },
  look({ target }) {
    if (!profesor) return;
    if (target === 'slide') profesor.glance(screenToWorld(proyeccion.getBoundingClientRect().left + proyeccion.offsetWidth / 2, window.innerHeight * 0.35, planeWall), 2000);
    else if (elementFor(target)) profesor.glance(elementWorld(elementFor(target)), 2000);
  },
  materialize() { reveal.t = 0; },
};

const early = [];
window.classroom = {
  get profesor() { return profesor; }, // depuración
  cmd(c) {
    if (!profesor && c.op !== 'deck') { early.push(c); return; }
    try { (ops[c.op] || (() => bridge.send('error', { message: `op desconocida: ${c.op}` })))(c); }
    catch (e) { bridge.send('error', { message: `${c.op}: ${e.message}` }); }
  },
  state() { return { slideIndex, ready: !!profesor, zoomed }; },
};

// ------------------------------------------------------------------ bucle
const reveal = { t: -1 };
function resize() {
  const w = window.innerWidth, h = window.innerHeight;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  // En pantallas angostas alejar la cámara para que el profesor quepa entero
  camera.position.z = 7.2 * Math.max(1, 1.9 / camera.aspect);
  camera.updateProjectionMatrix();
  if (profesor && !profesor.walk && !profesor.aim.side) profesor.root.position.x = homeX();
}
window.addEventListener('resize', resize);

function frame() {
  const dt = Math.min(clock.getDelta(), 1 / 20);
  const t = clock.elapsedTime;
  uniforms.uTime.value = t;
  // Parpadeo del proyector y glitches ocasionales
  uniforms.uFlicker.value = 0.94 + Math.sin(t * 37) * 0.02 + (Math.random() < 0.006 ? -0.25 : 0);
  uniforms.uGlitch.value = Math.random() < 0.012 ? 1 : damp(uniforms.uGlitch.value, 0, 20, dt);
  if (reveal.t >= 0) {
    reveal.t += dt;
    uniforms.uReveal.value = -0.1 + (reveal.t / 2.2) * 2.2;
    if (reveal.t > 2.2) { uniforms.uReveal.value = 10; reveal.t = -1; }
  }
  if (profesor) {
    profesor.update(dt, t);
  }
  renderer.render(scene, camera);
  requestAnimationFrame(frame);
}

// ------------------------------------------------------------------ arranque
async function boot() {
  resize();
  const gltf = await new GLTFLoader().loadAsync(MODEL_URL);
  profesor = new Profesor(gltf);
  scene.add(profesor.root);
  profesor.root.position.x = homeX();
  document.getElementById('carga').setAttribute('data-listo', '');
  reveal.t = 0;
  frame();
  bridge.send('ready', { clips: Object.keys(profesor.actions), morphs: Object.keys(profesor.morph) });
  early.splice(0).forEach((c) => window.classroom.cmd(c));

  // Modo demo en navegador (sin Flutter): ?demo=1
  if (new URLSearchParams(location.search).has('demo')) {
    const d = await (await fetch('../lessons/bd_nube.json')).json();
    window.classroom.cmd({ op: 'deck', deck: d });
    demoVoice();
  }
}
boot().catch((e) => bridge.send('error', { message: `No se pudo cargar el aula: ${e.message}` }));

// ------------------------------------------------------------------ demo de navegador
// Sin la app: prueba la voz del contenedor Kokoro (docker compose up) con lip-sync y gestos.
function demoVoice() {
  const tts = new URLSearchParams(location.search).get('tts') || 'http://127.0.0.1:8880';
  const box = document.createElement('div');
  box.className = 'demo-voz';
  box.innerHTML = '<button type="button">Escuchar al profesor</button>';
  document.body.appendChild(box);
  const btn = box.querySelector('button');
  const lines = [
    ['¡Hola, Jair! Soy Jaime Farfán y hoy toca bases de datos. Tranquilo, que no duele… bueno, solo un poquito.', { op: 'gesture', name: 'wave' }],
    ['A ver, fíjate en esta tabla intermedia: la matrícula. Sin ella, un estudiante no podría llevar varios cursos.', { op: 'goto', index: 2 }, { op: 'point', el: 'matricula', hold: 5000 }],
    ['Ojo con esto: la base primaria recibe todas las escrituras, y el standby espera en otra zona por si algo falla.', { op: 'goto', index: 5 }, { op: 'point', el: 'primaria', hold: 5000 }],
  ];
  btn.onclick = async () => {
    btn.disabled = true;
    for (const [text, ...acts] of lines) {
      const r = await fetch(`${tts}/dev/captioned_speech`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ model: 'kokoro', input: text, voice: 'em_alex', response_format: 'mp3', stream: false, speed: 1.04, lang_code: 'e' }),
      }).catch(() => null);
      if (!r || !r.ok) { btn.textContent = 'Inicia el servidor de voz (docker compose up)'; break; }
      const j = await r.json();
      acts.forEach((a, k) => setTimeout(() => window.classroom.cmd(a), k * 700));
      const chars = [], starts = [], durs = [];
      for (const w of j.timestamps) {
        const step = ((w.end_time - w.start_time) * 1000) / Math.max(1, w.word.length);
        [...w.word].forEach((c, i) => { chars.push(c); starts.push(w.start_time * 1000 + i * step); durs.push(step); });
      }
      const audio = new Audio(`data:audio/mpeg;base64,${j.audio}`);
      window.classroom.cmd({ op: 'state', value: 'talking' });
      await audio.play();
      window.classroom.cmd({ op: 'timeline', chars, starts, durs, offset: 40 });
      await new Promise((res) => { audio.onended = res; });
    }
    window.classroom.cmd({ op: 'state', value: 'idle' });
    btn.disabled = false;
  };
}
