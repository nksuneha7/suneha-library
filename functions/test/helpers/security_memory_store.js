/* eslint-disable require-jsdoc, max-len */
"use strict";

// OFFLINE optimistic transaction model. NOT proof of Firestore isolation semantics.
class MemoryStore {
  constructor() {
    this.records = new Map();
    this.versions = new Map();
    this.collections = new Map();
    this.conflicts = 0;
    this.writes = 0;
  }
  doc(path) {
    return {path, kind: "document"};
  }
  collection(path) {
    return {path, kind: "collection"};
  }
  seed(path, data) {
    this.records.set(path, structuredClone(data));
    this.touch(path);
  }
  touch(path) {
    this.versions.set(path, (this.versions.get(path) || 0) + 1);
    const parent = path.slice(0, path.lastIndexOf("/"));
    this.collections.set(parent, (this.collections.get(parent) || 0) + 1);
  }
  read(path) {
    return structuredClone(this.records.get(path));
  }
  snapshot() {
    return [...this.records.entries()].map(([key, value]) => [key, structuredClone(value)])
        .sort(([a], [b]) => a.localeCompare(b));
  }
  async runTransaction(callback) {
    for (let attempt = 0; attempt < 30; attempt++) {
      const reads = new Map();
      const queries = new Map();
      const changes = [];
      const tx = {
        get: async (reference) => {
          if (changes.length) throw new Error("Transaction read after write");
          if (reference.kind === "collection") {
            queries.set(reference.path, this.collections.get(reference.path) || 0);
            const docs = [...this.records.entries()].filter(([key]) =>
              key.slice(0, key.lastIndexOf("/")) === reference.path).map(([key, data]) => ({
              id: key.slice(key.lastIndexOf("/") + 1), exists: true, data: () => structuredClone(data),
            }));
            return {docs, size: docs.length};
          }
          reads.set(reference.path, this.versions.get(reference.path) || 0);
          const data = this.read(reference.path);
          return {exists: data !== undefined, data: () => structuredClone(data)};
        },
        set: (reference, data, options) => changes.push({reference, data: structuredClone(data), options}),
        delete: (reference) => changes.push({reference, remove: true}),
      };
      const result = await callback(tx);
      if ([...reads].some(([key, version]) => (this.versions.get(key) || 0) !== version) ||
          [...queries].some(([key, version]) => (this.collections.get(key) || 0) !== version)) {
        this.conflicts++;
        continue;
      }
      for (const change of changes) {
        const key = change.reference.path;
        if (change.remove) this.records.delete(key);
        else {
          this.records.set(key, change.options && change.options.merge ?
          {...this.read(key), ...change.data} : change.data);
        }
        this.writes++;
        this.touch(key);
      }
      return result;
    }
    throw new Error("Offline transaction retries exhausted");
  }
}

module.exports = {MemoryStore};
