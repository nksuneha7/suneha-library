import {networkInterfaces} from 'node:os';

export const PROJECT = 'demo-suneha-main-renewal';
export const HOSTS = Object.freeze({
  FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9198',
  FIRESTORE_EMULATOR_HOST: '127.0.0.1:8188',
  FIREBASE_STORAGE_EMULATOR_HOST: '127.0.0.1:9298',
});

export function assertConfig(config) {
  const expected = {
    firestore: {rules: 'firestore.rules'},
    storage: {rules: 'storage.rules'},
    emulators: {
      auth: {host: '127.0.0.1', port: 9198},
      firestore: {host: '127.0.0.1', port: 8188},
      storage: {host: '127.0.0.1', port: 9298},
      ui: {enabled: false}, singleProjectMode: true,
    },
  };
  // Check every nested field; reject added Functions/hosting/deployment settings.
  function equal(a, b) {
    if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') {
      return a === b;
    }
    return JSON.stringify(Object.keys(a).sort()) === JSON.stringify(Object.keys(b).sort()) &&
      Object.keys(b).every((key) => equal(a[key], b[key]));
  }
  if (!equal(config, expected)) throw new Error('ISOLATION_CONFIG');
}

export function assertIsolation(env, interfaces = networkInterfaces(), platform = process.platform) {
  if (platform !== 'linux' || env.RENEWAL_CONTAINER !== 'network-none') {
    throw new Error('ISOLATION_CONTAINER_REQUIRED');
  }
  if (env.GCLOUD_PROJECT !== PROJECT || env.GOOGLE_CLOUD_PROJECT !== PROJECT) {
    throw new Error('ISOLATION_PROJECT');
  }
  for (const [key, value] of Object.entries(HOSTS)) {
    if (env[key] !== value) throw new Error('ISOLATION_HOST');
  }
  for (const [key, value] of Object.entries(env)) {
    if (!value) continue;
    if (/proxy|credential|service.?account|private.?key|access.?token|refresh.?token|firebase_token|firebase_config|node_options|node_path/i.test(key)) {
      throw new Error('ISOLATION_CREDENTIAL_OR_PROXY');
    }
    if (/project/i.test(key) && value !== PROJECT) throw new Error('ISOLATION_PROJECT');
  }
  const addresses = Object.values(interfaces).flat().filter(Boolean);
  if (!addresses.length || addresses.some((entry) => !entry.internal ||
      !['127.0.0.1', '::1'].includes(entry.address))) {
    throw new Error('ISOLATION_NETWORK');
  }
}

export function strictDenial(operation, code) {
  return Promise.resolve().then(operation).then(
    () => { throw new Error('UNEXPECTED_ALLOW'); },
    (error) => {
      if (error?.code !== code) throw new Error('PERMISSION_DENIAL_NOT_PROVEN');
    },
  );
}
