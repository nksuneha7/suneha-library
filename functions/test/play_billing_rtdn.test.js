/* eslint-disable require-jsdoc, max-len */
const {test} = require("node:test");
const assert = require("node:assert/strict");
const {handleNotification, notificationToken, reconcileGooglePlaySubscriptionRtdn} = require("../play_billing_rtdn");
const {fixture, token, hash, currentPath, purchasePath} = require("./play_lifecycle_test_support");
const payload = (type = 2) => ({packageName: "com.sunehalibrary.app",
  subscriptionNotification: {notificationType: type, purchaseToken: token}});

test("all subscription lifecycle types trigger Google refresh, not type-based entitlement", async () => {
  for (const type of [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 17, 18, 19, 20, 22, 99]) {
    const f = fixture();
    let queries = 0;
    await handleNotification({payload: payload(type), db: f.db, queryGoogle: async () => {
      queries++; return f.googlePurchase;
    }});
    assert.equal(queries, 1);
    assert.equal(f.records.get(currentPath).status, "active");
  }
});

test("SUBSCRIPTION_REVOKED re-queries Google and applies expired state", async () => {
  const f = fixture();
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_EXPIRED";
  await handleNotification({payload: payload(12), db: f.db, queryGoogle: async () => f.googlePurchase});
  assert.equal(f.records.get(currentPath).status, "expired");
});

test("subscription voided notification re-queries Google before changing entitlement", async () => {
  const f = fixture();
  const voided = {packageName: "com.sunehalibrary.app",
    voidedPurchaseNotification: {purchaseToken: token, productType: 1}};
  await handleNotification({payload: voided, db: f.db, queryGoogle: async () => f.googlePurchase});
  assert.equal(f.records.get(currentPath).status, "active");
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_EXPIRED";
  await handleNotification({payload: voided, db: f.db, queryGoogle: async () => f.googlePurchase});
  assert.equal(f.records.get(currentPath).status, "expired");
});

test("wrong package, test and one-time-product notifications cause no Google query or writes", async () => {
  for (const p of [
    {...payload(), packageName: "wrong.package"},
    {...payload(), testNotification: {version: "1.0"}},
    {packageName: "com.sunehalibrary.app", oneTimeProductNotification: {purchaseToken: token}},
    {packageName: "com.sunehalibrary.app", voidedPurchaseNotification: {purchaseToken: token, productType: 2}},
    {...payload(), voidedPurchaseNotification: {purchaseToken: token, productType: 1}},
    {...payload(), oneTimeProductNotification: {purchaseToken: token}},
    {...payload(), subscriptionNotification: {notificationType: -1, purchaseToken: token}},
    null, {}, {...payload(), subscriptionNotification: {purchaseToken: token}},
  ]) {
    const f = fixture();
    await handleNotification({payload: p, db: f.db, queryGoogle: async () => assert.fail("must not query Google")});
    assert.equal(f.writes.length, 0);
    assert.equal(notificationToken(p), null);
  }
});

test("unknown token logs safe recovery-needed condition, never claims or grants", async () => {
  const f = fixture();
  const unknown = {...payload(), subscriptionNotification: {notificationType: 4,
    purchaseToken: "unknown-synthetic-purchase-token"}};
  const logs = [];
  const result = await handleNotification({payload: unknown, db: f.db,
    queryGoogle: async () => assert.fail("must not query Google"), logger: {warn: (s) => logs.push(s)}});
  assert.equal(result.recoveryNeeded, true);
  assert.equal(f.writes.length, 0);
  assert.equal(logs.join(" ").includes(unknown.subscriptionNotification.purchaseToken), false);
});

test("duplicate Pub/Sub deliveries re-query but produce one transition/history", async () => {
  const f = fixture();
  const args = {payload: payload(), db: f.db, queryGoogle: async () => f.googlePurchase};
  await handleNotification(args);
  const before = f.writes.filter((p) => !p.startsWith("play_billing_reconciliation/")).length;
  await handleNotification(args);
  assert.equal(f.writes.filter((p) => !p.startsWith("play_billing_reconciliation/")).length, before);
});

test("Google timeout preserves valid entitlement and releases lease for retry", async () => {
  const f = fixture();
  const current = f.records.get(currentPath);
  await assert.rejects(handleNotification({payload: payload(12), db: f.db,
    queryGoogle: async () => {
      throw new Error("synthetic timeout");
    }}));
  assert.deepEqual(f.records.get(currentPath), current);
  assert.equal(f.writes.some((p) => p.startsWith("subscription_history/")), false);
  await handleNotification({payload: payload(), db: f.db, queryGoogle: async () => f.googlePurchase});
});

test("actual Pub/Sub handler ignores malformed/test/wrong-package envelopes before creating API clients", async (t) => {
  const logs = [];
  t.mock.method(console, "warn", (message) => logs.push(message));
  for (const p of [{packageName: "wrong"}, {...payload(), testNotification: {version: "1.0"}}]) {
    await reconcileGooglePlaySubscriptionRtdn.run({data: {message: {json: p}}});
  }
  await reconcileGooglePlaySubscriptionRtdn.run({data: {message: {
    get json() {
      throw new Error("malformed synthetic envelope");
    },
  }}});
  assert.equal(logs.length, 1);
  assert.equal(logs[0].includes(token), false);
});

test("RTDN for old token does not overwrite newer Play or manual current access", async () => {
  for (const replacement of [
    {subscriptionId: "newer-play", googlePlay: {purchaseTokenHash: "newer-hash"}},
    {subscriptionId: "manual", assignedBy: "admin"},
  ]) {
    const f = fixture();
    const current = {...f.records.get(currentPath), ...replacement};
    f.records.set(currentPath, current);
    f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_EXPIRED";
    await handleNotification({payload: payload(12), db: f.db, queryGoogle: async () => f.googlePurchase});
    assert.deepEqual(f.records.get(currentPath), current);
  }
});

test("terminal linked-owner conflict is durably escalated, not repeatedly retried or granted", async () => {
  const f = fixture();
  const {hashToken} = require("../play_subscription_lifecycle");
  const linkedToken = "other-owner-linked-token";
  f.googlePurchase.linkedPurchaseToken = linkedToken;
  f.records.set(`play_billing_purchases/${hashToken(linkedToken)}`, {ownerUid: "owner-B"});
  const current = f.records.get(currentPath);
  const logs = [];
  const args = {payload: payload(), db: f.db, eventId: "synthetic-message-id",
    queryGoogle: async () => f.googlePurchase, logger: {error: (...fields) => logs.push(fields)}};
  const result = await handleNotification(args);
  assert.equal(result.terminal, true);
  assert.equal(result.reason, "play-linked-owner-mismatch");
  assert.deepEqual(f.records.get(currentPath), current);
  const path = `play_billing_recovery/${hash}_play-linked-owner-mismatch`;
  assert.equal(f.records.get(path).status, "needs-review");
  assert.equal(f.records.get(path).lastMessageId, "synthetic-message-id");
  await handleNotification(args);
  assert.equal(f.records.get(path).occurrenceCount, 2);
  assert.equal([...f.records.keys()].filter((p) => p.startsWith("play_billing_recovery/")).length, 1);
  assert.equal(JSON.stringify(logs).includes(token), false);
  assert.equal(JSON.stringify(logs).includes(linkedToken), false);
});

test("missing global record creates a recovery case, never a partial subscription or changed entitlement", async () => {
  const f = fixture();
  f.records.delete("subscriptions/play-existing");
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_EXPIRED";
  const current = f.records.get(currentPath);
  const index = f.records.get(purchasePath);
  const result = await handleNotification({payload: payload(12), db: f.db,
    queryGoogle: async () => f.googlePurchase, logger: {error: () => {}}});
  assert.equal(result.reason, "play-subscription-record-missing");
  assert.equal(f.records.has("subscriptions/play-existing"), false);
  assert.deepEqual(f.records.get(currentPath), current);
  assert.deepEqual(f.records.get(purchasePath), index);
  assert.equal(f.records.get(`play_billing_recovery/${hash}_play-subscription-record-missing`).status, "needs-review");
});

test("Google deterministic API failures escalate with sanitized evidence; transient failures retry", async () => {
  for (const status of [400, 403, 404, 410, 429, 500, 503]) {
    const f = fixture();
    const current = f.records.get(currentPath);
    const logs = [];
    const args = {payload: payload(), db: f.db,
      logger: {error: (...fields) => logs.push(fields)}, queryGoogle: async () => {
        const error = new Error(`https://google.invalid/subscriptions/tokens/${token}`);
        error.response = {status};
        throw error;
      }};
    if ([400, 403, 410].includes(status)) {
      const result = await handleNotification(args);
      assert.equal(result.terminal, true);
      assert.equal([...f.records.keys()].filter((p) => p.startsWith("play_billing_recovery/")).length, 1);
    } else {
      await assert.rejects(handleNotification(args), (e) =>
        e.message.includes("retry required") && !e.message.includes(token));
      assert.equal([...f.records.keys()].some((p) => p.startsWith("play_billing_recovery/")), false);
    }
    assert.deepEqual(f.records.get(currentPath), current);
    assert.equal(JSON.stringify(logs).includes(token), false);
    assert.equal(JSON.stringify(logs).includes("https://"), false);
  }
});

test("terminal escalation persistence failure stays retryable, never silently acknowledges", async () => {
  const f = fixture();
  f.records.delete("subscriptions/play-existing");
  const db = {...f.db, collection: (path) => {
    if (path === "play_billing_recovery") throw new Error(`Synthetic write failure ${token}`);
    return f.db.collection(path);
  }};
  await assert.rejects(handleNotification({payload: payload(), db,
    queryGoogle: async () => f.googlePurchase, logger: {error: () => {}}}), (e) =>
    e.message.includes("recovery persistence failed") && !e.message.includes(token));
  assert.equal([...f.records.keys()].some((p) => p.startsWith("play_billing_recovery/")), false);
  assert.equal(f.records.get(currentPath).status, "active");
});

test("unknown errors remain retryable rather than being discarded as terminal security failures", async () => {
  const {HttpsError} = require("firebase-functions/v2/https");
  const f = fixture();
  await assert.rejects(handleNotification({payload: payload(), db: f.db, queryGoogle: async () => {
    throw new HttpsError("permission-denied", `Unknown synthetic failure ${token}`);
  }}), (e) => e.message.includes("retry required") && !e.message.includes(token));
});

test("canceled pending replacement RTDN does not revoke its separately valid linked current", async () => {
  const f = fixture();
  const {hashToken} = require("../play_subscription_lifecycle");
  const linkedToken = "valid-linked-old-purchase-token";
  const linkedHash = hashToken(linkedToken);
  const linkedIndex = {...f.records.get(purchasePath), purchaseTokenHash: linkedHash, subscriptionId: "valid-old"};
  const current = {...f.records.get(currentPath), subscriptionId: "valid-old", googlePlay: {purchaseTokenHash: linkedHash}};
  f.records.set(`play_billing_purchases/${linkedHash}`, linkedIndex);
  f.records.set(currentPath, current);
  f.googlePurchase.subscriptionState = "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED";
  f.googlePurchase.linkedPurchaseToken = linkedToken;
  await handleNotification({payload: payload(20), db: f.db, queryGoogle: async () => f.googlePurchase});
  assert.deepEqual(f.records.get(currentPath), current);
  assert.deepEqual(f.records.get(`play_billing_purchases/${linkedHash}`), linkedIndex);
});

test("transaction-authoritative owner/global/product conflicts escalate without entitlement writes", async () => {
  for (const [reason, mutate] of [
    ["play-index-owner-mismatch", (f) => f.records.set(purchasePath, {...f.records.get(purchasePath), ownerUid: "owner-B"})],
    ["play-subscription-owner-mismatch", (f) => f.records.set("subscriptions/play-existing",
        {...f.records.get("subscriptions/play-existing"), ownerUid: "owner-B"})],
    ["play-lifecycle-product-mismatch", (f) => f.googlePurchase.lineItems[0].productId = "different-product"],
  ]) {
    const f = fixture();
    const current = f.records.get(currentPath);
    const result = await handleNotification({payload: payload(), db: f.db,
      logger: {error: () => {}}, queryGoogle: async () => {
        mutate(f);
        return f.googlePurchase;
      }});
    assert.equal(result.reason, reason);
    assert.deepEqual(f.records.get(currentPath), current);
    assert.equal(f.records.get(`play_billing_recovery/${hash}_${reason}`).status, "needs-review");
    assert.equal(f.writes.some((p) => p.startsWith("subscription_history/")), false);
  }
});
