/* Grove tree renderer (Backstage).
 *
 * One file, three hosts: the web panel (iframe), public share pages
 * (embed.html?u=<handle>) and the Flutter app (bundled copy, WebView).
 * Plain script on purpose: the app loads it from local assets with no
 * bundler. Needs three.js r128 + OrbitControls loaded first.
 *
 *   const t = BackstageTree.mount(el)
 *   t.setTree(state, { plant, seed })   // one tree; plant = seed-drop intro
 *   t.setGarden([{ id, name, state, me }])
 *   t.snapshot()                         // PNG data URL for share cards
 *
 * `state` is TreeState from plugins/tree/compute.ts.
 */
;(function () {
  const T = THREE

  const rng = (a) => () => {
    a |= 0
    a = (a + 0x6d2b79f5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
  const hash = (s) => {
    let h = 2166136261
    for (const c of String(s)) h = Math.imul(h ^ c.charCodeAt(0), 16777619)
    return h
  }
  const ease = (k) => (k <= 0 ? 1e-4 : k >= 1 ? 1 : 1 - Math.pow(1 - k, 3))
  const c01 = (x) => Math.min(1, Math.max(0, x))
  const clock = () => performance.now() / 1000

  // Messages to whoever hosts us: Flutter's JavaScriptChannel, or a parent
  // window when we're in an iframe.
  function post(msg) {
    try {
      if (window.TreeHost) window.TreeHost.postMessage(JSON.stringify(msg))
      else if (window.parent !== window)
        window.parent.postMessage({ backstageTree: msg }, '*')
    } catch {} // host gone (closed iframe): nothing to tell
  }

  // ─── Shared geometry and materials ──────────────────────────────────
  const ISLAND_R = 3 // each tree stands on a round floating island
  const std = (o) =>
    new T.MeshStandardMaterial(Object.assign({ flatShading: true }, o))
  // Wind: leaves and grass sway in the vertex shader (no per-frame CPU work).
  const wind = { value: 0 }
  const sway = (mat, amp) => {
    mat.onBeforeCompile = (sh) => {
      sh.uniforms.uTime = wind
      sh.vertexShader = ('uniform float uTime;\n' + sh.vertexShader).replace(
        '#include <begin_vertex>',
        `#include <begin_vertex>
        #ifdef USE_INSTANCING
          float ph = instanceMatrix[3].x * 2.1 + instanceMatrix[3].z * 1.7 + instanceMatrix[3].y;
          transformed.x += sin(uTime * 1.6 + ph) * ${amp.toFixed(3)} * position.y;
          transformed.z += cos(uTime * 1.2 + ph) * ${(amp * 0.7).toFixed(3)} * position.y;
        #endif`
      )
    }
    return mat
  }
  // Leaf card: a soft leaf silhouette with a midrib, tinted per instance.
  const leafTex = (() => {
    const c = document.createElement('canvas')
    c.width = 64
    c.height = 96
    const g = c.getContext('2d')
    const grad = g.createLinearGradient(0, 96, 0, 0)
    grad.addColorStop(0, '#d9d9d9')
    grad.addColorStop(1, '#ffffff')
    g.fillStyle = grad
    g.beginPath()
    g.moveTo(32, 94)
    g.bezierCurveTo(2, 70, 4, 22, 32, 2)
    g.bezierCurveTo(60, 22, 62, 70, 32, 94)
    g.fill()
    g.strokeStyle = 'rgba(0,0,0,0.18)'
    g.lineWidth = 2
    g.beginPath()
    g.moveTo(32, 92)
    g.lineTo(32, 10)
    g.stroke()
    const t = new T.CanvasTexture(c)
    t.anisotropy = 4
    return t
  })()
  // Blossom card: five round petals, tinted with the branch's skill colour.
  const bloomTex = (() => {
    const c = document.createElement('canvas')
    c.width = c.height = 64
    const g = c.getContext('2d')
    g.fillStyle = '#ffffff'
    for (let i = 0; i < 5; i++) {
      const a = (i / 5) * 6.283
      g.beginPath()
      g.arc(32 + Math.cos(a) * 15, 32 + Math.sin(a) * 15, 13, 0, 6.283)
      g.fill()
    }
    g.fillStyle = '#c9b48a'
    g.beginPath()
    g.arc(32, 32, 7, 0, 6.283)
    g.fill()
    return new T.CanvasTexture(c)
  })()
  const M = {
    bark: std({ color: 0x8a5a3a, roughness: 0.9 }),
    leaf: sway(
      new T.MeshLambertMaterial({
        map: leafTex,
        alphaTest: 0.5,
        side: T.DoubleSide
      }),
      0.09
    ),
    bloom: sway(
      new T.MeshLambertMaterial({
        map: bloomTex,
        alphaTest: 0.5,
        side: T.DoubleSide
      }),
      0.09
    ),
    meadow: std({ vertexColors: true, side: T.DoubleSide }),
    rock: std({ vertexColors: true, side: T.DoubleSide, roughness: 1 }),
    grass: sway(
      new T.MeshLambertMaterial({ vertexColors: true, side: T.DoubleSide }),
      0.06
    ),
    seed: std({ color: 0x8a5a3b }),
    sprout: std({ color: 0x7cc04a, side: T.DoubleSide }),
    stem: std({ color: 0x5fa83a }),
    center: std({ color: 0xf2b233 }),
    pebble: std({ color: 0x8b8378, roughness: 1 })
  }
  // Tuft of five bent blades, dark at the root and light at the tip.
  const tuftGeo = (() => {
    const pos = [],
      col = [],
      R = rng(3),
      base = new T.Color('#5c9a3a'),
      tip = new T.Color('#c8ee7a')
    for (let b = 0; b < 5; b++) {
      const a = (b / 5) * 6.283 + R(),
        r = 0.03 + R() * 0.04,
        x = Math.cos(a) * r,
        z = Math.sin(a) * r,
        lean = 0.12 + R() * 0.2,
        h = 0.7 + R() * 0.3,
        w = 0.05,
        px = Math.cos(a + 1.57) * w,
        pz = Math.sin(a + 1.57) * w,
        tx = x + Math.cos(a) * lean,
        tz = z + Math.sin(a) * lean
      pos.push(x - px, 0, z - pz, x + px, 0, z + pz, tx, h, tz)
      col.push(...base.toArray(), ...base.toArray(), ...tip.toArray())
    }
    const g = new T.BufferGeometry()
    g.setAttribute('position', new T.Float32BufferAttribute(pos, 3))
    g.setAttribute('color', new T.Float32BufferAttribute(col, 3))
    g.computeVertexNormals()
    return g
  })()
  const G = {
    tuft: tuftGeo,
    leafCard: new T.PlaneGeometry(0.2, 0.3).translate(0, 0.15, 0),
    bloomCard: new T.PlaneGeometry(0.24, 0.24),
    pebble: new T.DodecahedronGeometry(1, 0),
    fruit: new T.IcosahedronGeometry(0.11, 1),
    seed: new T.SphereGeometry(0.13, 8, 6),
    petal: new T.SphereGeometry(0.06, 6, 4)
      .scale(1, 0.35, 0.6)
      .translate(0.065, 0, 0),
    stem: new T.CylinderGeometry(0.012, 0.016, 1, 4).translate(0, 0.5, 0),
    center: new T.IcosahedronGeometry(0.038, 0),
    leaf: (() => {
      const g = new T.BufferGeometry()
      g.setAttribute(
        'position',
        new T.BufferAttribute(
          new Float32Array([
            0, 0, 0, 0.08, 0.11, 0.03, 0, 0.24, 0, 0, 0, 0, 0, 0.24, 0, -0.08,
            0.11, 0.03
          ]),
          3
        )
      )
      g.scale(1.35, 1.35, 1.35)
      g.computeVertexNormals()
      return g
    })()
  }
  const cache = {}
  const colorMat = (c, extra) =>
    cache[c + (extra ? 'e' : '')] ||
    (cache[c + (extra ? 'e' : '')] = std(
      extra ? { color: c, emissive: c, emissiveIntensity: 0.15 } : { color: c }
    ))
  const UP = new T.Vector3(0, 1, 0),
    m4 = new T.Matrix4(),
    sv = new T.Vector3(),
    tc = new T.Color()
  const AUTUMN = ['#e3a63b', '#d9772e', '#cdb24a'].map((c) => new T.Color(c))
  const BROWN = new T.Color('#9b7448'),
    WHITE = new T.Color('#ffffff')
  const EVERY = { has: () => true, size: 1 }
  const LEAF_DENSITY = 1.7, // small leaf cards, many of them: a full crown
    TREE_SCALE = 1.25,
    FALL = (ISLAND_R - 0.5) / TREE_SCALE // fallen leaves stay on the island

  // Triangles between rings of points (closed loops of equal length), one
  // flat colour per triangle: the island's grass skirt and rock underside.
  function rings(rows, colorOf, pos, col, faces) {
    for (let r = 0; r < rows.length - 1; r++) {
      const A = rows[r],
        B = rows[r + 1],
        m = A.length
      for (let i = 0; i < m; i++) {
        const j = (i + 1) % m
        for (const t of [
          [A[i], B[i], A[j]],
          [A[j], B[i], B[j]]
        ]) {
          pos.push(...t[0], ...t[1], ...t[2])
          const c = colorOf(r, i)
          col.push(c.r, c.g, c.b, c.r, c.g, c.b, c.r, c.g, c.b)
          if (faces) faces.push({ rim: true, v: (i * 0.618 + r * 0.31) % 1 })
        }
      }
    }
  }

  function geo(pos, col) {
    const g = new T.BufferGeometry()
    g.setAttribute('position', new T.Float32BufferAttribute(pos, 3))
    g.setAttribute('color', new T.Float32BufferAttribute(col, 3))
    g.computeVertexNormals()
    return g
  }

  // ─── One floating island with one tree ──────────────────────────────
  class Plot {
    constructor(seed) {
      this.seed = String(seed || 'tree')
      this.h = hash(this.seed)
      this.g = new T.Group()
      this.buildIsland()

      this.seedMesh = new T.Mesh(G.seed, M.seed)
      this.seedMesh.castShadow = true
      this.sprout = new T.Group()
      const st = new T.Mesh(
        new T.CylinderGeometry(0.015, 0.02, 0.25, 5).translate(0, 0.125, 0),
        M.sprout
      )
      this.sprout.add(st)
      ;[-1, 1].forEach((d) => {
        const l = new T.Mesh(G.leaf, M.sprout)
        l.position.y = 0.24
        l.rotation.set(0, d > 0 ? 0 : Math.PI, -d * 1.1)
        this.sprout.add(l)
      })
      this.g.add(this.seedMesh, this.sprout)
      this.hideSeed()

      this.flowers = new T.Group()
      this.g.add(this.flowers)
      this.prevKeys = new Set()
      this.fPrev = new Set()
      this.anim = []
      this.leafList = []
      this.fruits = []
      this.fl = []
      this.growing = false
      this.full = false
      this.t0 = this.fT0 = 0
    }

    // Meadow on top (painted per season), soil then rock tapering to a point
    // underneath, a few pebbles drifting alongside. The outline wobbles per
    // person, so no two islands in a garden match.
    buildIsland() {
      const R = rng(this.h + 5),
        p1 = R() * 6.3,
        p2 = R() * 6.3,
        SEG = 24
      const edge = (this.edge = (a) =>
        ISLAND_R * (1 + 0.05 * Math.sin(a * 3 + p1) + 0.03 * Math.sin(a * 5 + p2)))
      const ring = (y, s, jitter) =>
        Array.from({ length: SEG }, (_, k) => {
          const a = ((k + (jitter ? (R() - 0.5) * 0.4 : 0)) / SEG) * 6.283,
            e = edge(a) * s * (jitter ? 0.9 + R() * 0.18 : 1)
          return [Math.cos(a) * e, y, Math.sin(a) * e]
        })

      // Meadow: a gridded disc pulled in to the outline, faintly uneven.
      const top = new T.PlaneGeometry(ISLAND_R * 2.3, ISLAND_R * 2.3, 14, 14).rotateX(-Math.PI / 2)
      const tp = top.attributes.position
      for (let i = 0; i < tp.count; i++) {
        const x = tp.getX(i),
          z = tp.getZ(i),
          r = Math.hypot(x, z) || 1e-6,
          e = edge(Math.atan2(z, x)) * 0.995,
          k = Math.min(1, e / r)
        tp.setXYZ(i, x * k, r < e - 0.25 ? (R() - 0.5) * 0.06 : 0, z * k)
      }
      const flat = top.toNonIndexed().attributes.position.array
      const pos = Array.from(flat),
        col = new Array(flat.length).fill(0),
        faces = []
      for (let i = 0; i < flat.length; i += 9) faces.push({ v: R() })
      // Grass skirt around the rim.
      rings([ring(0, 1), ring(-0.24, 0.985)], () => tc, pos, col, faces)
      this.meadow = new T.Mesh(geo(pos, col), M.meadow)
      this.meadow.receiveShadow = true
      this.meadowFaces = faces

      // Soil band, then layered stone down to a point.
      const rp = [],
        rc = [],
        tip = [(R() - 0.5) * 0.6, -2.8, (R() - 0.5) * 0.6]
      const soil = new T.Color('#6b4a30'),
        stone = new T.Color()
      rings(
        [ring(-0.22, 0.985), ring(-0.6, 0.94, true), ring(-1.25, 0.7, true), ring(-2, 0.4, true), ring(-2.8, 0)].map(
          (row, i) => (i === 4 ? row.map(() => tip) : row)
        ),
        (r) => (r === 0 ? tc.copy(soil).offsetHSL(0, 0, (R() - 0.5) * 0.05) : stone.setHSL(0.07, 0.12, 0.33 + (r % 2) * 0.07 + R() * 0.06)),
        rp,
        rc
      )
      this.rock = new T.Mesh(geo(rp, rc), M.rock)
      this.g.add(this.meadow, this.rock)

      this.bits = Array.from({ length: 3 }, (_, i) => {
        const m = new T.Mesh(G.pebble, M.pebble),
          a = p1 + i * 2.2 + R(),
          r = ISLAND_R + 0.7 + R() * 0.8
        m.scale.setScalar(0.13 + R() * 0.2)
        m.position.set(Math.cos(a) * r, -0.5 - R() * 1.5, Math.sin(a) * r)
        m.rotation.set(R() * 6, R() * 6, 0)
        this.g.add(m)
        return { m, y: m.position.y, ph: R() * 6.3 }
      })
      this.baseY = 0
    }

    hideSeed() {
      this.seedMesh.scale.setScalar(1e-4)
      this.sprout.scale.setScalar(1e-4)
    }

    set(state, plant) {
      // Back after autumn/winter: the comeback is the reward, so bare
      // branches visibly regrow instead of snapping back to green.
      const spring =
        !plant && this.state && this.state.daysAway >= 4 && state.daysAway < 2
      this.state = state
      if (plant) {
        this.prevKeys = new Set()
        this.fPrev = new Set()
      } else if (this.prevKeys.size === 0) {
        // First draw without the intro: everything is already grown.
        this.prevKeys = this.fPrev = EVERY
      }
      this.paintGround()
      this.buildGrass()
      this.buildTree()
      this.buildFlowers(plant ? 6.2 : 0)
      if (plant && this.grass) this.grass.scale.y = 1e-4
      if (spring) {
        this.leafList.forEach((L) => (L.delay = Math.random() * 0.9))
        for (const x of this.anim)
          if (this.fruits.includes(x.obj)) x.delay = 0.8
        this.t0 = clock()
      }
    }

    // dry = streak broken for 2+ days; winter = 13+ days away (snow).
    season() {
      const s = this.state
      return s.daysAway >= 13
        ? 'winter'
        : s.daysAway >= 4
          ? 'autumn'
          : s.streak === 0 && s.daysAway >= 2
            ? 'dry'
            : 'green'
    }

    paintGround() {
      const se = this.season(),
        c = this.meadow.geometry.attributes.color
      this.meadowFaces.forEach((f, k) => {
        const v = f.v,
          rim = f.rim ? 0.09 : 0
        if (se === 'winter') tc.setHSL(0.58, 0.14, 0.9 - rim + v * 0.05)
        else if (se === 'green') tc.setHSL(0.26 + v * 0.03, 0.42, 0.4 - rim + v * 0.06)
        else if (se === 'dry') tc.setHSL(0.14, 0.36, 0.52 - rim + v * 0.06)
        else tc.setHSL(0.09 + v * 0.03, 0.42, 0.45 - rim + v * 0.06)
        for (let j = 0; j < 3; j++) c.setXYZ(k * 3 + j, tc.r, tc.g, tc.b)
      })
      c.needsUpdate = true
    }

    buildGrass() {
      const s = this.state,
        se = this.season()
      if (this.grass) {
        this.g.remove(this.grass)
        this.grass.dispose()
      }
      const R = rng(this.h + 99)
      // Streak = how lush: thick tufts along the edges, a scatter inside.
      const d = s.streak ? 0.35 + Math.min(1, s.streak / 14) * 0.65 : 0.3
      const list = []
      if (se !== 'winter')
        for (let b = 0, n = Math.round(160 * d); b < n; b++) {
          // Two thirds hug the rim, the rest scatter over the meadow.
          const a = R() * 6.283,
            edge = b % 3 !== 0,
            e = this.edge(a),
            r = edge ? e * (0.8 + R() * 0.15) : 0.8 + R() * (e * 0.78 - 0.8)
          list.push({
            x: Math.cos(a) * r,
            z: Math.sin(a) * r,
            h: (edge ? 0.36 : 0.22) * (0.7 + R() * 0.6) * (0.75 + d * 0.4),
            r: R() * 6.3,
            c:
              se === 'green'
                ? new T.Color().setHSL(0.24 + R() * 0.06, 0.55, 0.62 + R() * 0.2)
                : se === 'dry'
                  ? new T.Color().setHSL(0.13, 0.5, 0.85)
                  : new T.Color().setHSL(0.1 + R() * 0.04, 0.6, 0.8)
          })
        }
      this.grass = new T.InstancedMesh(G.tuft, M.grass, Math.max(1, list.length))
      this.grass.count = list.length
      this.grass.castShadow = true
      list.forEach((b, k) => {
        m4.compose(
          sv.set(b.x, 0, b.z),
          new T.Quaternion().setFromEuler(new T.Euler(0, b.r, 0)),
          new T.Vector3(b.h, b.h, b.h)
        )
        this.grass.setMatrixAt(k, m4)
        this.grass.setColorAt(k, b.c)
      })
      this.g.add(this.grass)
    }

    branch(a, b, r0, r1, key, delay) {
      this.keys.add(key)
      const len = a.distanceTo(b)
      const m = new T.Mesh(
        new T.CylinderGeometry(r1, r0, len, 6).translate(0, len / 2, 0),
        M.bark
      )
      m.position.copy(a)
      m.quaternion.setFromUnitVectors(UP, b.clone().sub(a).normalize())
      m.castShadow = true
      this.tree.add(m)
      this.anim.push({ obj: m, delay })
    }

    cluster(sk, c, rad, count, key, nd) {
      key += 'L'
      const R = rng(hash(this.seed + key)),
        fresh = !this.prevKeys.has(key)
      this.keys.add(key)
      count = Math.round(count * LEAF_DENSITY)
      for (let i = 0; i < count; i++) {
        const th = 6.283 * R(),
          ph = Math.acos(2 * R() - 1),
          w = Math.cbrt(0.3 + 0.7 * R())
        const p = new T.Vector3(
          Math.sin(ph) * Math.cos(th),
          Math.cos(ph) * 0.7 + 0.2,
          Math.sin(ph) * Math.sin(th)
        )
          .multiplyScalar(rad * w)
          .add(c)
        this.leafList.push({
          p,
          q: new T.Quaternion().setFromEuler(
            new T.Euler(R() * 6.3, R() * 6.3, R() * 6.3)
          ),
          s: 0.8 + R() * 0.7,
          r: R(),
          col: new T.Color().setHSL(
            0.22 + R() * 0.08,
            0.5 + R() * 0.18,
            0.4 + R() * 0.14
          ),
          delay: fresh ? nd + R() * 0.45 : -99
        })
      }
      // Blossoms in the skill's colour: you can read the tree's skills off
      // its crown. More as the skill levels up.
      if (sk)
        for (let i = 0, n = 4 + sk.level * 3; i < n; i++) {
          const th = 6.283 * R(),
            ph = Math.acos(2 * R() - 1)
          this.bloomList.push({
            p: new T.Vector3(Math.sin(ph) * Math.cos(th), Math.cos(ph) * 0.7 + 0.25, Math.sin(ph) * Math.sin(th))
              .multiplyScalar(rad * 1.02)
              .add(c),
            q: new T.Quaternion().setFromEuler(new T.Euler(R() * 6.3, R() * 6.3, R() * 6.3)),
            s: 0.8 + R() * 0.5,
            col: new T.Color(sk.color).lerp(WHITE, 0.3),
            delay: fresh ? nd + 0.3 + R() * 0.5 : -99
          })
        }
      // Fruit = mastery: only branches at level 5+, more often as they grow.
      if (sk && sk.level >= 5 && R() < (sk.level - 4) / 5) {
        const f = new T.Mesh(G.fruit, colorMat(sk.color, true))
        f.position
          .copy(c)
          .add(new T.Vector3((R() - 0.5) * rad, -rad * 0.5, (R() - 0.5) * rad))
        f.castShadow = true
        this.tree.add(f)
        this.fruits.push(f)
        this.anim.push({ obj: f, delay: fresh ? nd + 0.5 : -99 })
      }
    }

    grow(sk, a, dir, len, r, depth, maxD, key, nd) {
      const R = rng(hash(this.seed + key)),
        fresh = !this.prevKeys.has(key)
      const b = a.clone().addScaledVector(dir, len)
      this.branch(a, b, r, r * 0.66, key, fresh ? nd : -99)
      const nd2 = fresh ? nd + 0.28 : 0
      if (depth >= maxD) {
        this.cluster(
          sk,
          b,
          0.42 + sk.level * 0.04,
          40 + sk.level * 10,
          key,
          nd2
        )
        return
      }
      if (depth >= 1 || sk.level >= 3)
        this.cluster(sk, a.clone().lerp(b, 0.6), 0.28, 16, key + 'm', nd2)
      const kids = R() < 0.45 ? 3 : 2
      for (let c = 0; c < kids; c++) {
        const axis = new T.Vector3(R() - 0.5, R() - 0.5, R() - 0.5)
          .cross(dir)
          .normalize()
        const d = dir.clone().applyAxisAngle(axis, 0.35 + R() * 0.45)
        d.y += 0.25
        d.normalize()
        this.grow(
          sk,
          b,
          d,
          len * (0.68 + R() * 0.12),
          r * 0.66,
          depth + 1,
          maxD,
          key + '/' + c,
          nd2
        )
      }
    }

    buildTree() {
      const s = this.state
      if (this.tree) {
        this.tree.traverse((o) => {
          if (o.geometry && o.geometry !== G.fruit) o.geometry.dispose()
        })
        this.g.remove(this.tree, this.leaves, this.blooms)
        this.leaves.dispose()
        this.blooms.dispose()
      }
      this.tree = new T.Group()
      this.g.add(this.tree)
      this.anim = []
      this.leafList = []
      this.bloomList = []
      this.fruits = []
      this.keys = new Set()

      const total = Math.min(s.total || 0, 40),
        general = Math.min(s.general || 0, 30)
      const H = 0.9 + total * 0.085,
        tr = 0.1 + total * 0.0065
      const p0 = new T.Vector3(0, 0, 0),
        p1 = new T.Vector3(0.05, H * 0.45, 0.03),
        p2 = new T.Vector3(-0.04, H, 0.02)
      const tf = !this.prevKeys.has('t0')
      this.branch(p0, p1, tr, tr * 0.85, 't0', tf ? 0 : -99)
      this.branch(p1, p2, tr * 0.85, tr * 0.6, 't1', tf ? 0.3 : -99)
      this.cluster(
        null,
        p2.clone().add(new T.Vector3(0, 0.15, 0)),
        0.4 + total * 0.025 + general * 0.012,
        26 + total * 5 + general * 4,
        'crown',
        tf ? 0.6 : 0
      )

      const skills = (s.skills || []).slice(0, 7)
      const spin = (this.h % 628) / 100
      skills.forEach((sk, i) => {
        if (!sk.level) return
        const n = skills.length
        const at = p0
          .clone()
          .lerp(p2, 0.48 + 0.45 * (n > 1 ? i / (n - 1) : 0.5))
        const az = i * 2.39996 + spin,
          el = 0.9 - sk.level * 0.025
        const dir = new T.Vector3(
          Math.sin(el) * Math.cos(az),
          Math.cos(el),
          Math.sin(el) * Math.sin(az)
        )
        this.grow(
          sk,
          at,
          dir,
          0.55 + sk.level * 0.16,
          tr * (0.45 + sk.level * 0.03),
          0,
          sk.level >= 8 ? 3 : sk.level >= 5 ? 2 : sk.level >= 2 ? 1 : 0,
          'k:' + sk.name,
          tf ? 0.5 : 0
        )
      })

      this.leaves = new T.InstancedMesh(
        G.leafCard,
        M.leaf,
        Math.max(1, this.leafList.length)
      )
      this.leaves.count = this.leafList.length
      this.leaves.castShadow = true
      this.leaves.receiveShadow = true
      this.tree.scale.setScalar(TREE_SCALE)
      this.leaves.scale.setScalar(TREE_SCALE)
      this.blooms = new T.InstancedMesh(G.bloomCard, M.bloom, Math.max(1, this.bloomList.length))
      this.blooms.count = this.bloomList.length
      this.blooms.scale.setScalar(TREE_SCALE)
      this.bloomList.forEach((B, i) => this.blooms.setColorAt(i, B.col))
      this.g.add(this.leaves, this.blooms)
      this.full = this.prevKeys.size === 0
      this.prevKeys = this.keys
      this.growing = true
      this.t0 = clock()
      this.applyAway()
      if (!this.full) {
        if (this.grass) this.grass.scale.y = 1
        this.hideSeed()
      }
    }

    // Neglect never kills the tree (branches are skills you earned); it
    // moves it through seasons: thirsty → autumn → leaves fall → winter.
    applyAway() {
      const n = this.state.daysAway || 0,
        turn = c01((n - 1) / 5),
        fall = c01((n - 4) / 9)
      this.leafList.forEach((L, i) => {
        if (L.r < fall) {
          if (!L.gp) {
            L.gp = new T.Vector3(L.p.x * 1.2 + (L.r - 0.5), 0, L.p.z * 1.2 - (L.r - 0.5))
            const k = Math.hypot(L.gp.x, L.gp.z) / FALL
            if (k > 1) L.gp.multiplyScalar(1 / k)
          }
          L.fp = L.gp
          L.fp.y = n >= 13 ? -0.4 : 0.015 // winter: under the snow
          L.fq =
            L.gq ||
            (L.gq = new T.Quaternion().setFromEuler(
              new T.Euler(-Math.PI / 2, 0, L.r * 40)
            ))
          tc.copy(L.col).lerp(BROWN, 0.85)
        } else {
          L.fp = L.p
          L.fq = L.q
          tc.copy(L.col)
          if (L.r < turn * 1.1) tc.lerp(AUTUMN[((L.r * 97) | 0) % 3], 0.85)
        }
        this.leaves.setColorAt(i, tc)
      })
      if (this.leaves.instanceColor)
        this.leaves.instanceColor.needsUpdate = true
      this.fruits.forEach((f) => (f.visible = n < 4))
      this.blooms.visible = n < 4 // blossoms are the first thing to go
    }

    buildFlowers(offset) {
      this.flowers.clear()
      this.fl = []
      const keys = new Set()
      ;(this.state.flowers || []).forEach((h, hi) => {
        for (let n = 0; n < Math.min(7, h.count); n++) {
          const key = h.id + '-' + n,
            R = rng(hash(this.seed + 'f' + key))
          keys.add(key)
          const a = R() * 6.283,
            r = 0.9 + R() * (this.edge(a) - 1.3),
            x = Math.cos(a) * r,
            z = Math.sin(a) * r
          const f = new T.Group(),
            hgt = 0.2 + R() * 0.2
          f.position.set(x, 0, z)
          const st = new T.Mesh(G.stem, M.stem)
          st.scale.y = hgt
          f.add(st)
          const head = new T.Group()
          head.position.y = hgt
          head.rotation.set((R() - 0.5) * 0.5, R() * 6.3, (R() - 0.5) * 0.5)
          for (let p = 0; p < 5; p++) {
            const m = new T.Mesh(G.petal, colorMat(h.color))
            m.rotation.set(0, p * 1.2566, 0.35)
            head.add(m)
          }
          head.add(new T.Mesh(G.center, M.center))
          f.add(head)
          f.traverse((o) => (o.castShadow = true))
          f.scale.setScalar(1e-4)
          this.flowers.add(f)
          this.fl.push({
            obj: f,
            delay: this.fPrev.has(key) ? -99 : offset + n * 0.15 + hi * 0.1
          })
        }
      })
      this.fPrev = keys
      this.fT0 = clock()
    }

    update(now) {
      const ph = (this.h % 100) / 16
      this.g.position.y = this.baseY + Math.sin(now * 0.7 + ph) * 0.06
      for (const b of this.bits) b.m.position.y = b.y + Math.sin(now * 0.9 + b.ph) * 0.12
      const ft = now - this.fT0
      for (const f of this.fl)
        f.obj.scale.setScalar(1.8 * ease((ft - f.delay) / 0.6))
      if (!this.growing) return
      const raw = now - this.t0,
        t = this.full ? (raw - 2.2) / 1.8 : raw
      let done = true
      if (this.full) {
        const fallK = c01(raw / 0.7),
          hop = Math.abs(Math.sin(c01((raw - 0.7) / 0.4) * Math.PI)) * 0.15
        this.seedMesh.position.set(0, 0.1 + (1 - fallK * fallK) * 4 + hop, 0)
        this.seedMesh.rotation.z =
          raw > 1.1 && raw < 1.7 ? Math.sin(raw * 30) * 0.25 : 0
        this.seedMesh.scale
          .set(1, 0.75, 1)
          .multiplyScalar(1 - c01((raw - 1.6) / 0.4) + 1e-4)
        this.sprout.scale.setScalar(
          ease((raw - 1.6) / 0.5) * (1 - c01((raw - 2.6) / 0.5)) + 1e-4
        )
        if (this.grass) this.grass.scale.y = ease((raw - 5) / 1.2)
        if (raw < 6.3) done = false
      }
      for (const a of this.anim) {
        const k = ease((t - a.delay) / 0.55)
        a.obj.scale.setScalar(k)
        if (k < 1) done = false
      }
      this.leafList.forEach((L, i) => {
        const k = ease((t - L.delay) / 0.5)
        if (k < 1) done = false
        m4.compose(L.fp, L.fq, sv.setScalar(L.s * k))
        this.leaves.setMatrixAt(i, m4)
      })
      this.leaves.instanceMatrix.needsUpdate = true
      this.bloomList.forEach((B, i) => {
        const k = ease((t - B.delay) / 0.5)
        if (k < 1) done = false
        m4.compose(B.p, B.q, sv.setScalar(B.s * k))
        this.blooms.setMatrixAt(i, m4)
      })
      this.blooms.instanceMatrix.needsUpdate = true
      if (done) {
        this.growing = false
        if (this.full) post({ type: 'planted' })
      }
    }

    dispose() {
      this.g.traverse((o) => {
        if (o.isInstancedMesh) o.dispose()
      })
    }
  }

  // ─── Scene ───────────────────────────────────────────────────────────
  // Sky follows the clock (dawn, day, golden hour, night) and the season
  // tints it. ?hour=21 pins the clock, for screenshots.
  const SKY = {
    dawn: { top: '#8fa9dc', bottom: '#ffd6bf', sun: '#ffd2b0', sunI: 0.75, hemi: ['#ffe7d6', '#8a7a6a', 0.7], elev: 4 },
    day: { top: '#79b4e8', bottom: '#e4f2ef', sun: '#fff6e6', sunI: 0.85, hemi: ['#fff8ec', '#b5a68c', 0.8], elev: 12 },
    golden: { top: '#6f86cf', bottom: '#ffc08f', sun: '#ffb877', sunI: 0.9, hemi: ['#ffe0c0', '#9a7f6a', 0.65], elev: 4 },
    night: { top: '#0b1430', bottom: '#2a3a66', sun: '#a9bbff', sunI: 0.75, hemi: ['#7a8cc8', '#26304e', 0.85], elev: 10 }
  }
  const SEASON_TINT = { dry: '#e9dcc0', autumn: '#f2c9a0', winter: '#dfe6ee' }
  const pinnedHour = new URLSearchParams(location.search).get('hour')
  function period() {
    const d = new Date(),
      h = pinnedHour != null ? +pinnedHour : d.getHours() + d.getMinutes() / 60
    return h < 5 || h >= 19.5 ? 'night' : h < 8 ? 'dawn' : h < 17 ? 'day' : 'golden'
  }

  function mount(el) {
    const scene = new T.Scene()
    const renderer = new T.WebGLRenderer({
      antialias: true,
      preserveDrawingBuffer: true
    })
    // Sky gradient lives in the scene (not CSS) so share snapshots carry it.
    const skyCanvas = document.createElement('canvas')
    skyCanvas.width = 2
    skyCanvas.height = 256
    const sky = new T.CanvasTexture(skyCanvas)
    scene.background = sky
    scene.fog = new T.Fog(0xffffff, 30, 80)
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2))
    renderer.shadowMap.enabled = true
    renderer.shadowMap.type = T.PCFSoftShadowMap
    renderer.domElement.style.display = 'block'
    // Labels are absolutely positioned inside el; don't clobber a fixed host.
    if (getComputedStyle(el).position === 'static')
      el.style.position = 'relative'
    el.appendChild(renderer.domElement)
    const labels = document.createElement('div')
    labels.style.cssText =
      'position:absolute;inset:0;pointer-events:none;font:700 11px/1.25 ui-rounded,system-ui,sans-serif;color:#1e3a2b'
    el.appendChild(labels)

    const cam = new T.PerspectiveCamera(30, 1, 0.1, 400)

    // Soft dot: white everywhere, the falloff only in alpha. (A canvas
    // texture comes back premultiplied on iOS and draws a dark ring.)
    const dot = (() => {
      const d = new Uint8Array(32 * 32 * 4).fill(255)
      for (let i = 0; i < 32 * 32; i++)
        d[i * 4 + 3] = 255 * c01(1 - Math.hypot((i % 32) - 15.5, ((i / 32) | 0) - 15.5) / 16) ** 1.5
      const t = new T.DataTexture(d, 32, 32)
      t.needsUpdate = true
      return t
    })()

    // Stars: a dome of points, night only.
    const stars = (() => {
      const R = rng(42),
        pos = []
      for (let i = 0; i < 260; i++) {
        const th = R() * 6.283,
          y = 0.15 + R() * 0.85,
          r = Math.sqrt(1 - y * y)
        pos.push(Math.cos(th) * r * 150, y * 150, Math.sin(th) * r * 150)
      }
      const g = new T.BufferGeometry()
      g.setAttribute('position', new T.Float32BufferAttribute(pos, 3))
      return new T.Points(
        g,
        new T.PointsMaterial({ color: 0xdfe6ff, size: 2.6, sizeAttenuation: false, fog: false })
      )
    })()
    scene.add(stars)

    // Weather: a few dozen soft dots — pollen rising, leaves or snow
    // falling, fireflies at night.
    const WN = 46,
      wpos = new Float32Array(WN * 3),
      wseed = Array.from({ length: WN }, (_, i) => rng(i + 1)())
    const wgeo = new T.BufferGeometry()
    wgeo.setAttribute('position', new T.BufferAttribute(wpos, 3))
    const wmat = new T.PointsMaterial({
      map: dot,
      size: 7,
      sizeAttenuation: false,
      transparent: true,
      depthWrite: false
    })
    const weather = new T.Points(wgeo, wmat)
    weather.visible = false
    scene.add(weather)
    let weatherKind = 'green'
    function setWeather(kind) {
      weatherKind = kind
      weather.visible = kind !== 'dry'
      wmat.color.set(
        kind === 'night' ? '#e8ff9a' : kind === 'winter' ? '#ffffff' : kind === 'autumn' ? '#e3913a' : '#fff6c9'
      )
      wmat.blending = kind === 'night' ? T.AdditiveBlending : T.NormalBlending
      wmat.size = kind === 'night' ? 10 : kind === 'winter' ? 6 : kind === 'autumn' ? 8 : 5
      wmat.opacity = kind === 'green' ? 0.75 : 0.95
    }
    function stepWeather(now) {
      if (!weather.visible) return
      const night = weatherKind === 'night',
        fallSpeed = weatherKind === 'green' ? -0.12 : night ? -0.05 : weatherKind === 'autumn' ? 0.35 : 0.25
      for (let i = 0; i < WN; i++) {
        const r = wseed[i],
          span = 7,
          y = (((r * 50 - now * fallSpeed * (0.6 + r)) % span) + span) % span
        wpos[i * 3] = Math.sin(r * 91 + now * (night ? 0.8 : 0.4)) * (night ? 0.8 : 0.4) + (r - 0.5) * 6.5
        wpos[i * 3 + 1] = y + 0.1
        wpos[i * 3 + 2] = Math.cos(r * 53 + now * 0.3) * 0.4 + (rng(i + 7)() - 0.5) * 6.5
      }
      if (night) wmat.opacity = 0.55 + Math.sin(now * 3) * 0.35
      wgeo.attributes.position.needsUpdate = true
    }

    const controls = new T.OrbitControls(cam, renderer.domElement)
    controls.enableDamping = true
    controls.enablePan = false
    controls.maxPolarAngle = Math.PI * 0.62 // a peek under the island

    const hemi = new T.HemisphereLight()
    const sun = new T.DirectionalLight()
    sun.castShadow = true
    sun.shadow.mapSize.set(2048, 2048)
    sun.shadow.bias = -0.0006
    scene.add(hemi, sun, sun.target)

    let plots = [],
      fitR = 4.8,
      view = new T.Vector3(1, 0.45, 1),
      target = new T.Vector3(0, 1.4, 0),
      span = 6,
      season = 'green',
      shown = null,
      gardenLabels = []

    // Paint the sky for the current hour and season; tell the host whether
    // it's dark so it can switch its own text to white.
    function applySky(force) {
      const per = period()
      if (per === shown && !force) return
      shown = per
      const P = SKY[per],
        night = per === 'night',
        bottom = new T.Color(P.bottom)
      if (SEASON_TINT[season]) bottom.lerp(new T.Color(SEASON_TINT[season]), night ? 0.1 : 0.4)
      const g = skyCanvas.getContext('2d'),
        grad = g.createLinearGradient(0, 0, 0, 256)
      grad.addColorStop(0, P.top)
      grad.addColorStop(1, '#' + bottom.getHexString())
      g.fillStyle = grad
      g.fillRect(0, 0, 2, 256)
      sky.needsUpdate = true
      scene.fog.color.copy(bottom)
      sun.color.set(P.sun)
      sun.intensity = P.sunI
      hemi.color.set(P.hemi[0])
      hemi.groundColor.set(P.hemi[1])
      hemi.intensity = P.hemi[2]
      stars.visible = night
      aimSun(P.elev)
      if (plots.length === 1) setWeather(night && (season === 'green' || season === 'dry') ? 'night' : season)
      post({ type: 'sky', dark: night })
    }
    function aimSun(elev) {
      sun.position.copy(target).add(new T.Vector3(5, elev, 3).setLength(20))
      sun.target.position.copy(target)
      const sc = sun.shadow.camera,
        r = span + 2
      sc.left = sc.bottom = -r
      sc.right = sc.top = r
      sc.near = 1
      sc.far = 40 + span * 2
      sc.updateProjectionMatrix()
    }

    // Distance that fits a sphere of radius fitR, whatever the aspect.
    function fit() {
      const w = el.clientWidth || 1,
        h = el.clientHeight || 1,
        v = (cam.fov * Math.PI) / 360,
        hz = Math.atan(Math.tan(v) * (w / h))
      return fitR / Math.sin(Math.min(v, hz))
    }
    function frameCamera() {
      const w = el.clientWidth || 1,
        h = el.clientHeight || 1
      cam.aspect = w / h
      cam.updateProjectionMatrix()
      renderer.setSize(w, h, false)
      renderer.domElement.style.width = '100%'
      renderer.domElement.style.height = '100%'
      // Keep the angle the user orbited to; only the distance refits.
      const d = fit()
      cam.position.sub(controls.target).setLength(d).add(controls.target)
      controls.minDistance = d * 0.45
      controls.maxDistance = d * 1.6
    }
    function aim() {
      controls.target.copy(target)
      cam.position.copy(target).add(view.clone().setLength(10))
      frameCamera()
      const d = fit()
      scene.fog.near = d * 1.1
      scene.fog.far = d * 3
      applySky(true)
      controls.update()
    }
    function clear() {
      plots.forEach((p) => {
        scene.remove(p.g)
        p.dispose()
      })
      plots = []
      labels.innerHTML = ''
      gardenLabels = []
    }

    function setTree(state, o) {
      o = o || {}
      const seed = o.seed || 'me'
      // Same seed = same person: update in place so only new growth animates.
      if (plots.length !== 1 || plots[0].seed !== String(seed)) {
        clear()
        plots = [new Plot(seed)]
        scene.add(plots[0].g)
        o.plant = o.plant !== false
      }
      plots[0].set(state, !!o.plant)
      season = plots[0].season()
      fitR = 4.6
      span = 6
      target.set(0, 1.5, 0)
      view.set(1, 0.42, 1)
      controls.autoRotate = o.rotate !== false
      controls.autoRotateSpeed = 0.7
      aim()
    }

    // Archipelago: islands in rows, the back rows higher so they peek over
    // the front, each bobbing on its own beat.
    function setGarden(entries) {
      clear()
      season = 'green'
      weather.visible = false
      const n = Math.max(1, entries.length),
        cols = Math.min(3, Math.ceil(Math.sqrt(n))),
        rows = Math.ceil(n / cols),
        gx = 7,
        gz = 7.5
      entries.forEach((e, i) => {
        const p = new Plot(e.id || e.name),
          r = Math.floor(i / cols),
          inRow = Math.min(cols, n - r * cols),
          c = i % cols
        p.g.position.set((c - (inRow - 1) / 2) * gx + (r % 2) * 1.2, 0, -r * gz)
        p.baseY = r * 1.4 + ((p.h % 7) - 3) * 0.12
        scene.add(p.g)
        p.set(e.state, false)
        plots.push(p)
        const tag = document.createElement('div')
        tag.style.cssText =
          'position:absolute;transform:translate(-50%,0);text-align:center;white-space:nowrap;background:rgba(255,255,255,.88);border-radius:10px;padding:4px 9px;box-shadow:0 2px 8px rgba(0,0,0,.14)'
        tag.innerHTML = `${(e.me ? 'You' : e.name).replace(/</g, '&lt;')}<br><span style="font-weight:600;color:#6f7d73">+${e.state.leavesThisWeek} this week</span>`
        labels.appendChild(tag)
        gardenLabels.push({ el: tag, p })
      })
      target.set(0.6, 1.2 + (rows - 1) * 0.7, (-(rows - 1) * gz) / 2)
      fitR = Math.max(5, ((cols - 1) * gx) / 2 + 4, ((rows - 1) * gz) / 2 + 3.8)
      span = Math.max(cols * gx, rows * gz)
      view.set(0, 0.55, 1)
      controls.autoRotate = false
      aim()
    }

    const ro = new ResizeObserver(frameCamera)
    ro.observe(el)
    const v = new T.Vector3()
    let skyCheck = 0
    ;(function frame() {
      const now = clock()
      wind.value = now
      if (now - skyCheck > 30) {
        skyCheck = now
        applySky()
      }
      stepWeather(now)
      for (const p of plots) p.update(now)
      controls.update()
      renderer.render(scene, cam)
      if (gardenLabels.length) {
        const w = el.clientWidth,
          h = el.clientHeight
        for (const l of gardenLabels) {
          v.copy(l.p.g.position).add(sv.set(0, -0.35, ISLAND_R)).project(cam)
          l.el.style.left = ((v.x + 1) / 2) * w + 'px'
          l.el.style.top = ((1 - v.y) / 2) * h + 'px'
          l.el.style.display = v.z < 1 ? '' : 'none'
        }
      }
      requestAnimationFrame(frame)
    })()

    return {
      setTree,
      setGarden,
      snapshot() {
        renderer.render(scene, cam)
        return renderer.domElement.toDataURL('image/png')
      }
    }
  }

  window.BackstageTree = { mount, post }
})()
