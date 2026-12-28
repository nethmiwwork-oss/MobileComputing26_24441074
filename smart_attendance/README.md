# Smart Attendance and Offline Synchronization System

A Flutter app for Android. Lecturers create sessions and show a QR code.
Students scan it, with or without internet. Every scan is saved in SQLite first
and uploaded to Cloud Firestore when the server can be reached.

## Set it up

You need Flutter 3.44 or later, Android Studio with an emulator or a phone, and
Node.js 22 or later (for the Firebase tools).

**1. Unzip the project** and open the folder in VS Code or Android Studio.

**2. Run `setup.bat`** (on macOS or Linux, `./setup.sh`). It adds the `android`
folder and downloads the packages.

**3. Connect Firebase.**

1. Create a project at https://console.firebase.google.com.
2. Under Authentication, enable the *Email/Password* sign-in method.
3. Under Firestore Database, create a database in production mode. Pick a region
   close to you, because it affects the latency you will measure.
4. In the project folder, run:

   ```
   npm install -g firebase-tools
   dart pub global activate flutterfire_cli
   firebase login
   flutterfire configure --platforms=android
   firebase deploy --only firestore:rules --project YOUR_PROJECT_ID
   ```

   `flutterfire configure` replaces `lib/firebase_options.dart`. If Windows
   cannot find `flutterfire`, add `%LOCALAPPDATA%\Pub\Cache\bin` to your PATH.

**4. Start the app** with `flutter run`.

**5. Create the lecturer.** Everybody registers as a student, so that nobody can
make themselves a lecturer. Register an account in the app, open the Firebase
console, go to Firestore > `users` > that account, and change `role` from
`student` to `lecturer`. Log out and in again.

### Testing on one emulator

An emulator has no real camera. In debug builds the lecturer's QR screen has
*Copy code* and the student's scan screen has *Paste code*. Create a session,
copy the code, log out, log in as a student, and paste it. Turn on airplane mode
before pasting to see the offline flow. Release builds do not have these buttons.

## Run the tests

```
flutter test
```

The tests cover QR validation, duplicate and expired scans, synchronization
failures and the experiments. They use a real SQLite database and a simulated
cloud.

The security rules have their own tests, which need Node.js and Java 21 or
later:

```
cd firebase/tests
npm install
npm test
```

## Run the experiments (sections 7 to 9 of the report)

1. Log in as a student and open the menu > *Experiments*.
2. On Wi-Fi, run all three experiments.
3. Switch to mobile data and run the first two again.
4. Tap *Copy CSV* and save the text as `analysis/results.csv`.
5. On the computer:

   ```
   cd analysis
   pip install -r requirements.txt
   python analyze.py results.csv
   ```

`analysis/output` then holds the filled tables for sections 9.1 to 9.3 and two
graphs. Use a release build (`flutter run --release`) on a physical phone for the
figures you report.

How each value is measured:

| Measure | Method |
| --- | --- |
| Synchronization time | From the start of a sync run until every pending record is confirmed by the server and marked as synced in SQLite. Up to 4 records upload at once. |
| Response latency | From sending one record until the server confirms it. |
| Offline reliability | 20 scans for each scenario. Offline: records still in SQLite after the database is closed and reopened. The other two: records found on the server afterwards. |

Mention these points in the report:

- One upload before each run is not measured. It opens the connection.
- The outage is simulated by switching off Firestore's network. The phone still
  looks connected, which is the harder case described in section 3.4. Repeat the
  test by hand with airplane mode as well.
- Experiment records go to a separate collection, `benchmark_records`, and are
  deleted afterwards. The first experiment writes 541 records each time.
  Compare that with the current daily limits of the free Firebase plan.

## How it works

```
Scan > validate > SQLite (Pending) > SyncService > Firestore > SQLite (Synced)
                       ^                  |
                       +---- on failure --+  stays Pending, retried after 5 s,
                                             10 s, 20 s ... up to 5 min
```

A sync starts when the app opens or returns to the front, after a scan, when the
phone joins a network, and when the user taps *Sync now*.

| Report section | Code |
| --- | --- |
| 4.2, 4.7, 6.5 SQLite and database design | `lib/data/local_database.dart` |
| 4.3, 6.6 Firestore | `lib/firebase/`, `firestore.rules` |
| 4.4, 6.7 Synchronization | `lib/services/sync_service.dart` |
| 4.5, 6.3 QR code creation | `lib/models/qr_payload.dart`, `lib/screens/session_screen.dart` |
| 6.2 Authentication and roles | `lib/firebase/auth_service.dart` |
| 6.4, 6.8 Scanning and error handling | `lib/services/attendance_service.dart`, `lib/screens/scan_screen.dart` |
| 7, 8 Experiments | `lib/experiments/` |
| 9 Tables and graphs | `analysis/analyze.py` |

### Differences from the report

- **Records are saved in SQLite even when online.** Section 4.6 sends them
  straight to the cloud in that case. Saving first means a record survives if the
  connection drops or the app closes during the upload.
- **There is a third status, Rejected.** The server checks every record against
  the lecturer's session. A record it refuses, for example from a forged QR code,
  stays on the phone with the reason instead of being retried forever.
- **Creating a session needs internet.** Showing an existing QR code does not.

### Known limits

- Students can share a photo of the QR code (section 11, item 6).
- The time of an offline scan comes from the phone's clock, which a student can
  change. The lecturer's list shows when a record was uploaded late.
- Synchronization runs while the app is open. Uploading in the background is
  item 4 of the future improvements.
