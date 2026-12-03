/* eslint-disable require-jsdoc, max-len */
const {Timestamp} = require("firebase-admin/firestore");
const {hashToken} = require("../play_subscription_lifecycle");
const token = "synthetic-lifecycle-purchase-token";
const hash = hashToken(token);
const currentPath = "users/owner-A/subscription/current";
const purchasePath = `play_billing_purchases/${hash}`;
function fixture() {
  const endDate = Timestamp.fromMillis(Date.now() + 86400000);
  const snapshot = {planId: "plan", planVersion: 7, schemaVersion: 2,
    limits: {students: {value: 50}}, features: {reports: true}, status: "active", endDate};
  const index = {ownerUid: "owner-A", subscriptionId: "play-existing", productId: "product",
    basePlanId: "monthly", purchaseToken: token, purchaseTokenHash: hash,
    endDate, entitlementSnapshot: snapshot, subscriptionState: "SUBSCRIPTION_STATE_ACTIVE"};
  const current = {subscriptionId: index.subscriptionId, assignedBy: "google_play",
    status: "active", endDate, entitlementSnapshot: snapshot,
    googlePlay: {purchaseTokenHash: hash}};
  const records = new Map([[purchasePath, index], [currentPath, current],
    ["subscriptions/play-existing", {...current, ownerUid: "owner-A"}]]);
  const writes = [];
  let queue = Promise.resolve();
  let repeat = false;
  let retryHook;
  const ref = (path) => ({path, id: path.split("/").pop(),
    collection: (name) => collection(`${path}/${name}`),
    get: async () => ({exists: records.has(path), data: () => records.get(path)})});
  const collection = (path) => ({doc: (id) => ref(`${path}/${id}`)});
  const db = {collection, runTransaction: (callback) => {
    const result = queue.then(async () => {
      const run = async () => {
        let writing = false;
        const staged = [];
        const value = await callback({get: (document) => {
          if (writing) throw new Error("Firestore read after write");
          return document.get();
        }, set: (document, data, options) => {
          writing = true;
          staged.push([document.path, data, options]);
        }});
        return {value, staged};
      };
      let attempt = await run();
      if (repeat) {
        repeat = false;
        if (retryHook) {
          const hook = retryHook; retryHook = null;
          hook();
        }
        attempt = await run(); // First attempt is discarded, as with a transaction conflict.
      }
      for (const [path, data, options] of attempt.staged) {
        records.set(path, options && options.merge ? {...records.get(path), ...data} : data);
        writes.push(path);
      }
      return attempt.value;
    });
    queue = result.catch(() => {});
    return result;
  }};
  const googlePurchase = {subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
    lineItems: [{productId: "product", offerDetails: {basePlanId: "monthly"},
      expiryTime: endDate.toDate().toISOString(), autoRenewingPlan: {autoRenewEnabled: true}}]};
  return {db, records, writes, googlePurchase,
    retryNextTransaction: (hook) => {
      repeat = true; retryHook = hook;
    }};
}
module.exports = {fixture, token, hash, currentPath, purchasePath};
