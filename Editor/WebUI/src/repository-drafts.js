const database = "ada-playground-repository-drafts-v1";

async function transaction(mode, work) {
  const db = await new Promise((resolve, reject) => {
    const request = indexedDB.open(database, 1);
    request.onerror = () => reject(request.error);
    request.onsuccess = () => resolve(request.result);
    request.onupgradeneeded = () => {
      const store = request.result.createObjectStore("drafts", {
        keyPath: "id",
      });
      store.createIndex("branch", "key");
    };
  });
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction("drafts", mode);
      const store = tx.objectStore("drafts");
      let result;
      tx.oncomplete = () => resolve(result);
      tx.onabort = () => reject(tx.error);
      tx.onerror = () => reject(tx.error);
      work(store, (value) => {
        result = value;
      });
    });
  } finally {
    db.close();
  }
}

export const repositoryDrafts = {
  list(key) {
    return transaction("readonly", (store, result) => {
      const request = store.index("branch").getAll(key);
      request.onsuccess = () =>
        result(request.result.sort((a, b) => b.updated - a.updated));
    });
  },
  save(key, handle, value) {
    return transaction("readwrite", (store, result) => {
      const id = handle?.id ?? key;
      const request = store.get(id);
      request.onsuccess = () => {
        const previous = request.result;
        const matches = (previous?.stamp ?? null) === (handle?.stamp ?? null);
        if (!value) {
          if (matches && previous) store.delete(id);
          result(null);
          return;
        }
        const draft = {
          ...value,
          key,
          id: matches ? id : `${key}:${crypto.randomUUID()}`,
          stamp: crypto.randomUUID(),
          updated: Date.now(),
          recovered: !matches || !!previous?.recovered,
        };
        store.put(draft);
        result({
          id: draft.id,
          stamp: draft.stamp,
          recovered: draft.recovered,
        });
      };
    });
  },
};
