/* eslint-disable require-jsdoc, max-len */

const ANDROID_PUBLISHER_SCOPE =
  "https://www.googleapis.com/auth/androidpublisher";

let cachedAndroidPublisher = null;

function getAndroidPublisher() {
  if (!cachedAndroidPublisher) {
    const {google} = require("googleapis");
    const googleAuth = new google.auth.GoogleAuth({
      scopes: [ANDROID_PUBLISHER_SCOPE],
    });
    cachedAndroidPublisher = google.androidpublisher({
      version: "v3",
      auth: googleAuth,
    });
  }
  return cachedAndroidPublisher;
}

module.exports = {
  ANDROID_PUBLISHER_SCOPE,
  getAndroidPublisher,
};
