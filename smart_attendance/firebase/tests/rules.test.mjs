// Checks firestore.rules against the Firestore emulator. Needs Node.js and
// Java. Run with: npm install && npm test
import { after, before, beforeEach, test } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp,
  setDoc, Timestamp, updateDoc, where,
} from 'firebase/firestore';

const minutes = (n) => Timestamp.fromMillis(Date.now() + n * 60_000);
const start = minutes(-10);
const expiry = minutes(5);
let env;

const as = (uid) =>
  env.authenticatedContext(uid, { email: `${uid}@example.com` }).firestore();

const profile = (uid, role = 'student') => ({
  user_id: uid, name: uid, email: `${uid}@example.com`, role,
});

const record = (uid, changes = {}, session = 's1') => ({
  attendance_id: `${session}_${uid}`,
  student_id: uid,
  session_id: session,
  lecturer_id: 'lecturer',
  subject: 'Mobile Computing',
  session_date: start,
  expiry_time: expiry,
  marked_time: minutes(-5),
  uploaded_time: serverTimestamp(),
  ...changes,
});

const save = (uid, data, name = 'attendance_records') =>
  setDoc(doc(as(uid), name, data.attendance_id), data);

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-smart-attendance',
    firestore: {
      rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});
after(() => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'users/student'), profile('student'));
    await setDoc(doc(db, 'users/other'), profile('other'));
    await setDoc(doc(db, 'users/lecturer'), profile('lecturer', 'lecturer'));
    await setDoc(doc(db, 'users/lecturer2'), profile('lecturer2', 'lecturer'));
    await setDoc(doc(db, 'attendance_sessions/s1'), {
      session_id: 's1', subject: 'Mobile Computing', lecturer_id: 'lecturer',
      session_date: start, expiry_time: expiry,
    });
  });
});

test('users register as students and cannot promote themselves', async () => {
  await assertSucceeds(setDoc(doc(as('new'), 'users/new'), profile('new')));
  await assertFails(setDoc(doc(as('bad'), 'users/bad'), profile('bad', 'lecturer')));
  await assertFails(updateDoc(doc(as('student'), 'users/student'), { role: 'lecturer' }));
});

test('profiles are visible to their owner and to lecturers', async () => {
  await assertSucceeds(getDoc(doc(as('student'), 'users/student')));
  await assertSucceeds(getDoc(doc(as('lecturer'), 'users/student')));
  await assertFails(getDoc(doc(as('student'), 'users/other')));
});

test('only lecturers create sessions', async () => {
  const session = (uid) => ({
    session_id: 's2', subject: 'Networks', lecturer_id: uid,
    session_date: start, expiry_time: expiry,
  });
  await assertFails(setDoc(doc(as('student'), 'attendance_sessions/s2'), session('student')));
  await assertFails(setDoc(doc(as('lecturer'), 'attendance_sessions/s2'), session('lecturer2')));
  await assertSucceeds(setDoc(doc(as('lecturer'), 'attendance_sessions/s2'), session('lecturer')));
});

test('a student can upload a record, and repeat the upload', async () => {
  const data = record('student');
  await assertSucceeds(save('student', data));
  await assertSucceeds(save('student', data));
});

test('a repeated upload cannot change the marked time', async () => {
  await assertSucceeds(save('student', record('student')));
  await assertFails(save('student', record('student', { marked_time: minutes(-6) })));
});

test('forged records are refused', async () => {
  await assertFails(save('student', record('other')));
  await assertFails(save('student', record('student', {}, 'missing')));
  await assertFails(save('student', record('student', { attendance_id: 'copy_student' })));
  await assertFails(save('student', record('student', { expiry_time: minutes(60) })));
  await assertFails(save('student', record('student', { marked_time: minutes(-60) })));
  await assertFails(save('student', record('student', { marked_time: minutes(6) })));
  await assertFails(save('student', record('student', { extra: true })));
});

test('records are visible to the student and the session lecturer', async () => {
  await save('student', record('student'));
  const path = 'attendance_records/s1_student';
  await assertSucceeds(getDoc(doc(as('student'), path)));
  await assertFails(getDoc(doc(as('other'), path)));
  await assertFails(getDoc(doc(as('lecturer2'), path)));

  const list = (uid, field, value) =>
    getDocs(query(collection(as(uid), 'attendance_records'), where(field, '==', value)));
  await assertSucceeds(list('student', 'student_id', 'student'));
  await assertSucceeds(list('lecturer', 'lecturer_id', 'lecturer'));
  await assertFails(list('other', 'student_id', 'student'));
  await assertFails(list('lecturer2', 'session_id', 's1'));
});

test('a student can ask for an own record that does not exist', async () => {
  await assertSucceeds(getDoc(doc(as('student'), 'attendance_records/s9_student')));
  await assertFails(getDoc(doc(as('student'), 'attendance_records/s9_other')));
});

test('attendance cannot be deleted by students', async () => {
  await save('student', record('student'));
  await assertFails(deleteDoc(doc(as('student'), 'attendance_records/s1_student')));
});

test('benchmark records belong to the user who made them', async () => {
  const data = record('student', { lecturer_id: 'benchmark', subject: 'Benchmark' }, 'bench-1');
  await assertSucceeds(save('student', data, 'benchmark_records'));
  await assertFails(getDoc(doc(as('other'), 'benchmark_records/bench-1_student')));
  await assertFails(deleteDoc(doc(as('other'), 'benchmark_records/bench-1_student')));
  await assertSucceeds(deleteDoc(doc(as('student'), 'benchmark_records/bench-1_student')));
});
