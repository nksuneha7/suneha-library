/* eslint-disable no-console, max-len, require-jsdoc */

const {initializeApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

initializeApp();

const {
  buildMigrationPlan,
  applyMigrationPlan,
} = require("../phone_index_migration");

async function main() {
  const apply = process.argv.includes("--apply");
  const db = getFirestore();
  const snapshot = await db.collection("users").get();
  const superAdmins = await db.collection("super_admins").get();
  const superAdminUids = new Set(superAdmins.docs.map((doc) => doc.id));
  const owners = snapshot.docs
      .filter((doc) => !superAdminUids.has(doc.id))
      .map((doc) => ({uid: doc.id, ...doc.data()}));
  const plan = buildMigrationPlan(owners);
  console.log(JSON.stringify({
    mode: apply ? "apply" : "dry-run",
    skippedSuperAdmins: snapshot.size - owners.length,
    totalOwners: plan.totalOwners,
    validPhones: plan.validPhones,
    invalidPhones: plan.invalidPhones,
    missingPhones: plan.missingPhones,
    uniqueCanonicalPhones: plan.uniqueCanonicalPhones,
    collisionPhones: plan.collisionPhones,
    eligibleForCreation: plan.eligible.length,
    collisions: plan.collisions,
  }, null, 2));
  if (!apply) return;
  if (plan.collisions.length > 0) {
    throw new Error("Resolve all duplicate phone collisions before apply mode.");
  }
  const result = await applyMigrationPlan(db, plan);
  console.log(JSON.stringify(result, null, 2));
  if (result.conflicts.length > 0) {
    throw new Error("Existing phone index ownership conflicts were not overwritten.");
  }
}

main().catch((error) => {
  console.error(error && error.message ? error.message : "Migration failed.");
  process.exitCode = 1;
});
