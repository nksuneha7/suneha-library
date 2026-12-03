# Dependency preparation only. No app code, credentials or tests execute during build.
# Versions match the preserved real-schema test tooling; no dependency upgrades.
FROM eclipse-temurin:21-jre-jammy AS java
FROM node:24.14.1-bookworm-slim
COPY --from=java /opt/java/openjdk /opt/java/openjdk
ENV JAVA_HOME=/opt/java/openjdk
ENV PATH=/opt/java/openjdk/bin:$PATH
ENV FIREBASE_EMULATORS_PATH=/opt/emulators
RUN npm install --prefix /opt/test-tools --ignore-scripts --no-audit --no-fund \
    firebase-tools@15.28.1 firebase@12.4.0 @firebase/rules-unit-testing@5.0.2
RUN /opt/test-tools/node_modules/.bin/firebase setup:emulators:firestore --non-interactive && \
    /opt/test-tools/node_modules/.bin/firebase setup:emulators:storage --non-interactive
WORKDIR /suite
COPY firebase.renewal-emulator.json firestore.rules storage.rules ./
COPY test/renewal_security/*.mjs ./test/renewal_security/
ENV HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_CACHE_HOME=/tmp/home/.cache
ENV FIREBASE_CLI_DISABLE_UPDATE_CHECK=true CI=true
ENV GCLOUD_PROJECT=demo-suneha-main-renewal GOOGLE_CLOUD_PROJECT=demo-suneha-main-renewal
ENV FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9198
ENV FIRESTORE_EMULATOR_HOST=127.0.0.1:8188 FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9298
ENV RENEWAL_CONTAINER=network-none JAVA_TOOL_OPTIONS=-Xmx512m
USER 10001:10001
ENTRYPOINT ["node", "--max-old-space-size=128", "test/renewal_security/run.mjs"]
