"use strict";

// A small in-memory stand-in for firebase-admin (Firestore
// and Storage), enough to run the NUBi functions in tests
// without the internet or the real project.

const DELETE = Symbol("delete");
const STAMP = Symbol("serverTimestamp");

class Timestamp {
  constructor(ms) {
    this.ms = ms;
  }
  toMillis() {
    return this.ms;
  }
  static now() {
    return new Timestamp(Date.now());
  }
  static fromMillis(ms) {
    return new Timestamp(ms);
  }
}

const FieldValue = {
  serverTimestamp: () => ({[STAMP]: true}),
  increment: (n) => ({__inc: n}),
  arrayUnion: (...items) => ({__union: items}),
  delete: () => ({[DELETE]: true}),
};

function isPlain(v) {
  return v && typeof v === "object" && !Array.isArray(v) && !(v instanceof Timestamp) &&
    v.__inc === undefined && v.__union === undefined && !v[DELETE] && !v[STAMP];
}

function resolve(old, value) {
  if (value && value[STAMP]) return Timestamp.now();
  if (value && value.__inc !== undefined) return (Number(old) || 0) + value.__inc;
  if (value && value.__union) {
    const list = Array.isArray(old) ? old.slice() : [];
    for (const item of value.__union) if (!list.includes(item)) list.push(item);
    return list;
  }
  if (isPlain(value)) {
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      if (v && v[DELETE]) continue;
      out[k] = resolve(undefined, v);
    }
    return out;
  }
  return value;
}

function merge(old, value) {
  const out = isPlain(old) ? {...old} : {};
  for (const [k, v] of Object.entries(value)) {
    if (v && v[DELETE]) {
      delete out[k];
    } else if (isPlain(v)) {
      out[k] = merge(out[k], v);
    } else {
      out[k] = resolve(out[k], v);
    }
  }
  return out;
}

function clone(v) {
  if (v instanceof Timestamp) return v;
  if (Array.isArray(v)) return v.map(clone);
  if (v && typeof v === "object") {
    const out = {};
    for (const [k, x] of Object.entries(v)) out[k] = clone(x);
    return out;
  }
  return v;
}

class FakeFirestore {
  constructor() {
    this.docs = new Map();
    this.counter = 0;
  }

  doc(path) {
    return new DocRef(this, path);
  }

  collection(path) {
    return new Query(this, path, []);
  }

  // Every collection with this name, anywhere.
  collectionGroup(name) {
    const db = this;
    const filters = [];
    const group = {
      where(field, op, value) {
        filters.push([field, op, value]);
        return group;
      },
      async get() {
        const docs = [...db.docs.entries()]
          .filter(([k]) => {
            const parts = k.split("/");
            return parts.length % 2 === 0 && parts[parts.length - 2] === name;
          })
          .filter(([, v]) => filters.every(([f, op, x]) => op === "==" && v[f] === x))
          .map(([k]) => new DocRef(db, k));
        const snaps = await Promise.all(docs.map((d) => d.get()));
        return {docs: snaps, size: snaps.length, empty: !snaps.length};
      },
    };
    return group;
  }

  batch() {
    const ops = [];
    const batch = {
      set: (ref, v, o) => ops.push(() => ref.set(v, o)) && batch,
      create: (ref, v) => ops.push(() => ref.create(v)) && batch,
      update: (ref, v) => ops.push(() => ref.update(v)) && batch,
      delete: (ref) => ops.push(() => ref.delete()) && batch,
      commit: async () => {
        for (const op of ops) await op();
      },
    };
    return batch;
  }

  async runTransaction(fn) {
    const ops = [];
    const tx = {
      get: (ref) => ref.get(),
      set: (ref, v, o) => ops.push(() => ref.set(v, o)),
      create: (ref, v) => ops.push(() => ref.create(v)),
      update: (ref, v) => ops.push(() => ref.update(v)),
      delete: (ref) => ops.push(() => ref.delete()),
    };
    const result = await fn(tx);
    for (const op of ops) await op();
    return result;
  }

  async getAll(...refs) {
    return Promise.all(refs.map((r) => r.get()));
  }

  async recursiveDelete(ref) {
    const prefix = `${ref.path}/`;
    for (const key of [...this.docs.keys()]) {
      if (key === ref.path || key.startsWith(prefix)) this.docs.delete(key);
    }
  }

  // Test helper: every document under a path prefix.
  under(prefix) {
    return [...this.docs.entries()]
      .filter(([k]) => k.startsWith(prefix))
      .map(([k, v]) => ({path: k, data: v}));
  }
}

class DocRef {
  constructor(db, path) {
    this.db = db;
    this.path = path;
    this.id = path.split("/").pop();
  }

  collection(name) {
    return new Query(this.db, `${this.path}/${name}`, []);
  }

  async get() {
    const v = this.db.docs.get(this.path);
    return {
      exists: v !== undefined,
      id: this.id,
      ref: this,
      data: () => (v === undefined ? undefined : clone(v)),
    };
  }

  async set(value, options) {
    const old = this.db.docs.get(this.path);
    this.db.docs.set(this.path, options && options.merge ? merge(old, value) : merge({}, value));
  }

  async create(value) {
    if (this.db.docs.has(this.path)) {
      const error = new Error("already exists");
      error.code = 6;
      throw error;
    }
    await this.set(value);
  }

  async update(value) {
    if (!this.db.docs.has(this.path)) throw new Error(`no document ${this.path}`);
    let out = clone(this.db.docs.get(this.path));
    for (const [key, v] of Object.entries(value)) {
      const parts = key.split(".");
      const nested = {};
      let at = nested;
      parts.forEach((p, i) => {
        at[p] = i === parts.length - 1 ? v : {};
        at = at[p];
      });
      out = merge(out, nested);
    }
    this.db.docs.set(this.path, out);
  }

  async delete() {
    this.db.docs.delete(this.path);
  }
}

class Query {
  constructor(db, path, filters, max) {
    this.db = db;
    this.path = path;
    this.filters = filters;
    this.max = max;
  }

  doc(id) {
    return new DocRef(this.db, `${this.path}/${id || `auto${++this.db.counter}`}`);
  }

  async add(value) {
    const ref = this.doc();
    await ref.set(value);
    return ref;
  }

  where(field, op, value) {
    return new Query(this.db, this.path, [...this.filters, [field, op, value]], this.max);
  }

  limit(n) {
    return new Query(this.db, this.path, this.filters, n);
  }

  select() {
    return this;
  }

  async get() {
    const depth = this.path.split("/").length + 1;
    let docs = [...this.db.docs.entries()]
      .filter(([k]) => k.startsWith(`${this.path}/`) && k.split("/").length === depth)
      .filter(([, v]) => this.filters.every(([f, op, x]) => op === "==" && v[f] === x))
      .map(([k]) => new DocRef(this.db, k));
    if (this.max) docs = docs.slice(0, this.max);
    const snaps = await Promise.all(docs.map((d) => d.get()));
    return {docs: snaps, size: snaps.length, empty: !snaps.length};
  }
}

class FakeBucket {
  constructor() {
    this.name = "test-bucket";
    this.files = new Map();
  }

  file(path) {
    const files = this.files;
    return {
      exists: async () => [files.has(path)],
      getMetadata: async () => {
        const f = files.get(path);
        if (!f) throw new Error("no file");
        return [{size: String(f.bytes.length), contentType: f.contentType}];
      },
      download: async () => [files.get(path).bytes],
      delete: async () => {
        files.delete(path);
      },
    };
  }

  async deleteFiles({prefix}) {
    for (const key of [...this.files.keys()]) {
      if (key.startsWith(prefix)) this.files.delete(key);
    }
  }
}

function fakeAdmin() {
  const db = new FakeFirestore();
  const bucket = new FakeBucket();
  const app = {options: {credential: {getAccessToken: async () => ({access_token: "google-token"})}}};
  const admin = {
    apps: [app],
    app: () => app,
    initializeApp: () => app,
    firestore: Object.assign(() => db, {FieldValue, Timestamp}),
    storage: () => ({bucket: () => bucket}),
    credential: {applicationDefault: () => app.options.credential},
  };
  return {admin, db, bucket};
}

module.exports = {fakeAdmin, Timestamp};
