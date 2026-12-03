'use strict';

process.env.FIRESTORE_EMULATOR_HOST =
  process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST =
  process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';

const http = require('http');
const { initializeApp } = require('firebase-admin/app');
const { FieldValue, Timestamp, getFirestore } =
  require('firebase-admin/firestore');

initializeApp({ projectId: 'my123-99994' });
const firestore = getFirestore();

const server = http.createServer((request, response) => {
  if (
    request.method !== 'POST' ||
   ![
     '/bootstrap',
     '/bootstrap-super-admin',
     '/bootstrap-student-reservation',
   ].includes(request.url)
  ) {
    response.writeHead(404).end('Not found');
    return;
  }

  let body = '';
  request.setEncoding('utf8');
  request.on('data', (chunk) => {
    body += chunk;
    if (body.length > 4096) request.destroy();
  });
  request.on('end', async () => {
    try {
      const data = JSON.parse(body);
      const { uid, email, studentId } = data;

      if (!/^[A-Za-z0-9_-]{1,128}$/.test(uid || '')) {
        throw new Error('Invalid test owner UID');
      }

      if (request.url === '/bootstrap-student-reservation') {
        if (!/^[A-Za-z0-9_-]{1,128}$/.test(studentId || '')) {
          throw new Error('Invalid test student ID');
        }

        await firestore
          .collection('users')
          .doc(uid)
          .collection('libraries')
          .doc('default_library')
          .collection('entitlement_internal')
          .doc('student_creation_lock')
          .collection('reservations')
          .doc(studentId)
          .set({
            ownerUid: uid,
            libraryId: 'default_library',
            studentId,
            token: 'emulator-test-reservation',
            createdAt: FieldValue.serverTimestamp(),
            expiresAt: Timestamp.fromMillis(
              Date.now() + 5 * 60 * 1000,
            ),
          });

        response.writeHead(200, { 'Content-Type': 'application/json' });
        response.end(JSON.stringify({ ok: true }));
        return;
      }

      if (typeof email !== 'string' || !email.endsWith('@example.test')) {
        throw new Error('Invalid test owner email');
      }

      if (request.url === '/bootstrap-super-admin') {
        if (!email.startsWith('crash-admin-')) {
          throw new Error('Invalid crash test admin email');
        }

        await firestore.collection('super_admins').doc(uid).set({
          role: 'super_admin',
          isActive: true,
          createdAt: FieldValue.serverTimestamp(),
        });
      } else {
        await firestore
          .collection('users')
          .doc(uid)
          .collection('subscription')
          .doc('current')
          .set({
            ownerUid: uid,
            status: 'active',
            planId: 'expense-idempotency-emulator',
            assignedBy: 'emulator-admin-bootstrap',
            endDate: Timestamp.fromMillis(
              Date.now() + 24 * 60 * 60 * 1000,
            ),
            createdAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          });
      }

      response.writeHead(200, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify({ ok: true }));
    } catch (error) {
      response.writeHead(400, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify({ error: String(error) }));
    }
  });
});

server.listen(9199, '127.0.0.1', () => {
  process.stdout.write('Expense emulator bootstrap listening on 127.0.0.1:9199\n');
});
