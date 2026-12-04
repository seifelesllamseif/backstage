/* Backstage Skill Tree renderer.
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
    } catch (e) {}
  }

  // ─── Shared geometry and materials ──────────────────────────────────
  const N = 12,
    C = 0.5,
    HALF = (N * C) / 2
  const std = (o) =>
    new T.MeshStandardMaterial(Object.assign({ flatShading: true }, o))
  const M = {
    bark: std({ color: 0x7a5236, roughness: 0.9 }),
    leaf: std({ side: T.DoubleSide, roughness: 0.8 }),
    slab: std({ color: 0xc9c1b4 }),
    tile: std({}),
    grass: std({}),
    seed: std({ color: 0x8a5a3b }),
    sprout: std({ color: 0x7cc04a, side: T.DoubleSide }),
    stem: std({ color: 0x5fa83a }),
    center: std({ color: 0xf2b233 })
  }
  const G = {
    slab: new T.BoxGeometry(N * C, 0.35, N * C),
    tile: new T.BoxGeometry(C, 0.12, C),
    fruit: new T.IcosahedronGeometry(0.08, 0),
    seed: new T.SphereGeometry(0.13, 8, 6),
    petal: new T.SphereGeometry(0.06, 6, 4)
      .scale(1, 0.35, 0.6)
      .translate(0.065, 0, 0),
    stem: new T.CylinderGeometry(0.012, 0.016, 1, 4).translate(0, 0.5, 0),
    center: new T.IcosahedronGeometry(0.038, 0),
    blade: new T.ConeGeometry(0.035, 1, 3).translate(0, 0.5, 0),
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
  const BROWN = new T.Color('#9b7448')
  const EVERY = { has: () => true, size: 1 }

  // ─── One tile with one tree ─────────────────────────────────────────
  class Plot {
    constructor(seed) {
      this.seed = String(seed || 'tree')
      this.h = hash(this.seed)
      this.g = new T.Group()
      const slab = new T.Mesh(G.slab, M.slab)
      slab.position.y = -0.12 - 0.175
      this.g.add(slab)
      const tiles = new T.InstancedMesh(G.tile, M.tile, N * N)
      tiles.receiveShadow = true
      const R = rng(7),
        pal = ['#ece6db', '#e2dbcf', '#d8d0c3', '#f0ebe3', '#d1c8ba'].map(
          (c) => new T.Color(c)
        )
      let k = 0
      for (let i = 0; i < N; i++)
        for (let j = 0; j < N; j++) {
          m4.makeTranslation(
            -HALF + C / 2 + i * C,
            -0.06 + R() * 0.012,
            -HALF + C / 2 + j * C
          )
          tiles.setMatrixAt(k, m4)
          tiles.setColorAt(k++, pal[(R() * 5) | 0])
        }
      this.g.add(tiles)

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

    buildGrass() {
      const s = this.state
      if (this.grass) {
        this.g.remove(this.grass)
        this.grass.dispose()
      }
      const R = rng(this.h + 99)
      const dry = s.streak === 0 && s.daysAway >= 2
      const d = s.streak ? Math.min(1, s.streak / 21) : 0.12
      const list = []
      for (let i = 0; i < N; i++)
        for (let j = 0; j < N; j++) {
          const ring = Math.min(i, j, N - 1 - i, N - 1 - j)
          if (ring > 1) continue
          const n = dry
            ? R() < 0.3
              ? 1
              : 0
            : Math.round(d * (ring ? 4 : 8) * (0.5 + R()))
          for (let b = 0; b < n; b++)
            list.push({
              x: -HALF + C / 2 + i * C + (R() - 0.5) * C,
              z: -HALF + C / 2 + j * C + (R() - 0.5) * C,
              h: (0.15 + R() * 0.3) * (0.6 + d * 0.6),
              rx: (R() - 0.5) * 0.6,
              rz: (R() - 0.5) * 0.6,
              c: dry
                ? new T.Color('#cdb46e')
                : new T.Color().setHSL(
                    0.25 + R() * 0.07,
                    0.7,
                    0.36 + R() * 0.18
                  )
            })
        }
      this.grass = new T.InstancedMesh(
        G.blade,
        M.grass,
        Math.max(1, list.length)
      )
      this.grass.count = list.length
      this.grass.castShadow = true
      list.forEach((b, k) => {
        m4.compose(
          sv.set(b.x, 0, b.z),
          new T.Quaternion().setFromEuler(new T.Euler(b.rx, 0, b.rz)),
          new T.Vector3(1, b.h, 1)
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
            0.22 + R() * 0.07,
            0.45 + R() * 0.2,
            0.44 + R() * 0.15
          ),
          delay: fresh ? nd + R() * 0.45 : -99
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
        this.g.remove(this.tree, this.leaves)
        this.leaves.dispose()
      }
      this.tree = new T.Group()
      this.g.add(this.tree)
      this.anim = []
      this.leafList = []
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
        G.leaf,
        M.leaf,
        Math.max(1, this.leafList.length)
      )
      this.leaves.count = this.leafList.length
      this.leaves.castShadow = true
      this.leaves.receiveShadow = true
      this.g.add(this.leaves)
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
          L.fp =
            L.gp ||
            (L.gp = new T.Vector3(
              Math.max(-2.8, Math.min(2.8, L.p.x * 1.2 + (L.r - 0.5))),
              0.015,
              Math.max(-2.8, Math.min(2.8, L.p.z * 1.2 - (L.r - 0.5)))
            ))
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
          let x, z
          do {
            x = (R() - 0.5) * (N * C - 0.4)
            z = (R() - 0.5) * (N * C - 0.4)
          } while (Math.hypot(x, z) < 0.9)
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
  function mount(el, opts) {
    opts = opts || {}
    const scene = new T.Scene()
    const renderer = new T.WebGLRenderer({
      antialias: true,
      preserveDrawingBuffer: true
    })
    renderer.setClearColor(opts.background || 0xf4efe6)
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
      'position:absolute;inset:0;pointer-events:none;font:600 11px/1.25 system-ui,sans-serif;color:#2b2722'
    el.appendChild(labels)

    const cam = new T.OrthographicCamera(-1, 1, 1, -1, 0.1, 200)
    const controls = new T.OrbitControls(cam, renderer.domElement)
    controls.enableDamping = true
    controls.enablePan = false
    controls.minZoom = 0.5
    controls.maxZoom = 3
    controls.maxPolarAngle = Math.PI * 0.46

    scene.add(new T.HemisphereLight(0xfff8ec, 0xb5a68c, 0.8))
    const sun = new T.DirectionalLight(0xffffff, 0.8)
    sun.castShadow = true
    sun.shadow.mapSize.set(2048, 2048)
    sun.shadow.bias = -0.0006
    scene.add(sun, sun.target)

    let plots = [],
      half = 4.6,
      halfW = 0, // garden: minimum half-width, so a tall phone fits it sideways
      target = new T.Vector3(0, 2.6, 0),
      gardenLabels = []

    function frameCamera() {
      const w = el.clientWidth || 1,
        h = el.clientHeight || 1,
        a = w / h,
        hw = Math.max(half * a, halfW),
        hh = hw / a
      cam.left = -hw
      cam.right = hw
      cam.top = hh
      cam.bottom = -hh
      cam.updateProjectionMatrix()
      renderer.setSize(w, h, false)
      renderer.domElement.style.width = '100%'
      renderer.domElement.style.height = '100%'
    }
    function aim(span) {
      cam.position.copy(target).add(new T.Vector3(12, 8, 12))
      controls.target.copy(target)
      sun.position.copy(target).add(new T.Vector3(5, 12, 3))
      sun.target.position.copy(target)
      const sc = sun.shadow.camera,
        r = span + 2
      sc.left = sc.bottom = -r
      sc.right = sc.top = r
      sc.near = 1
      sc.far = 40 + span * 2
      sc.updateProjectionMatrix()
      controls.update()
      frameCamera()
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
      half = 4.6
      halfW = 0
      target.set(0, 2.4, 0)
      controls.autoRotate = o.rotate !== false
      controls.autoRotateSpeed = 0.7
      aim(6)
      plots[0].set(state, !!o.plant)
    }

    function setGarden(entries) {
      clear()
      const n = Math.max(1, entries.length),
        cols = Math.ceil(Math.sqrt(n)),
        gap = 7.4
      entries.forEach((e, i) => {
        const p = new Plot(e.id || e.name)
        p.g.position.set((i % cols) * gap, 0, Math.floor(i / cols) * gap)
        scene.add(p.g)
        p.set(e.state, false)
        plots.push(p)
        const tag = document.createElement('div')
        tag.style.cssText =
          'position:absolute;transform:translate(-50%,0);text-align:center;white-space:nowrap;background:rgba(255,255,255,.82);border-radius:8px;padding:3px 7px;box-shadow:0 1px 3px rgba(0,0,0,.12)'
        const s = e.state,
          season =
            s.daysAway >= 13
              ? '❄️'
              : s.daysAway >= 4
                ? '🍂'
                : s.streak >= 7
                  ? '🔥'
                  : '🌱'
        tag.innerHTML = `${(e.me ? 'You' : e.name).replace(/</g, '&lt;')} ${season}<br><span style="font-weight:500;color:#6f675c">+${s.leavesThisWeek} this week</span>`
        labels.appendChild(tag)
        gardenLabels.push({
          el: tag,
          at: new T.Vector3(
            (i % cols) * gap + 3.2,
            -0.3,
            Math.floor(i / cols) * gap + 3.2
          )
        })
      })
      const rows = Math.ceil(n / cols)
      target.set(((cols - 1) * gap) / 2, 1.6, ((rows - 1) * gap) / 2)
      half = 3.2 + Math.max(cols, rows) * 3.1
      // Tall phones: also fit the grid sideways (isometric diagonal).
      halfW = Math.max(cols, rows) * gap * 0.45 + 1.5
      controls.autoRotate = false
      aim(Math.max(cols, rows) * gap)
    }

    const ro = new ResizeObserver(frameCamera)
    ro.observe(el)
    const v = new T.Vector3()
    ;(function frame() {
      const now = clock()
      for (const p of plots) p.update(now)
      controls.update()
      renderer.render(scene, cam)
      if (gardenLabels.length) {
        const w = el.clientWidth,
          h = el.clientHeight
        for (const l of gardenLabels) {
          v.copy(l.at).project(cam)
          l.el.style.left = ((v.x + 1) / 2) * w + 'px'
          l.el.style.top = ((1 - v.y) / 2) * h + 'px'
        }
      }
      requestAnimationFrame(frame)
    })()

    return {
      setTree,
      setGarden,
      replant() {
        if (plots.length === 1) plots[0].set(plots[0].state, true)
      },
      snapshot() {
        renderer.render(scene, cam)
        return renderer.domElement.toDataURL('image/png')
      }
    }
  }

  window.BackstageTree = { mount, post }
})()
