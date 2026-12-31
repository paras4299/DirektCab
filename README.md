# DirektCab

Customers book intercity cabs direct from drivers.

- `app/` Flutter app for Android and iPhone, for customers and drivers.
- `server/` Node.js server with PostgreSQL. Live updates go over WebSocket. It also serves:
  - `/` the public website, with a page for every driver and town
  - `/app/` the customer and driver app in a browser, already built
  - `/admin/` the admin dashboard

## 1. Get the Android app without a computer

1. Make a free account on github.com and create a **private** repository.
2. Upload everything in this folder, also the `.github` folder.
3. Open Settings > Secrets and variables > Actions > Variables. Add `API_URL` with your server address, like `https://direktcab.in`.
4. Open Actions > DirektCab > Run workflow. When it is done, download `DirektCab-Android`. It has an APK for your phone and an AAB for the Play Store.

The app needs a running server, so do step 2 below first.

## 2. Start the server

Rent a small Linux server with 2 GB memory and Docker. Point direktcab.in to its IP address. Then:

    cp .env.example .env      # fill in the values
    docker compose up -d --build

This starts the database, the server, https and a daily backup in `backups/`. Copy the backups to another place too. Open `https://direktcab.in/admin/`, log in with `ADMIN_EMAIL` and `ADMIN_PASSWORD`, then open Prices and rules for your UPI ID, plan price and team phone, and App controls for what customers see.

Values you need:

| Name | What it is |
| --- | --- |
| `DB_PASSWORD`, `SECRET`, `TURN_SECRET` | Three different long random texts. Make each one with `openssl rand -hex 32`. Never change `SECRET` later. |
| `ADMIN_EMAIL`, `ADMIN_PASSWORD` | Your admin login. Use a password of 10 or more characters that you use nowhere else. |
| `RESEND_KEY`, `MAIL_FROM` | Optional: password codes by email, from resend.com. Without it, you give the code from Admin > Customers. |
| `OLA_MAPS_KEY` | Address search and road routes, from maps.olakrutrim.com |
| `TILE_URL`, `TILE_CREDIT` | Map pictures from a paid tile service |
| `SAT_URL`, `SAT_CREDIT`, `SAT_ZOOM` | Satellite pictures from a paid service, its credit line and its deepest zoom, like 20 |
| `FCM_SERVICE_ACCOUNT` | Optional: messages when the app is closed (Firebase) |
| `RAZORPAY_...` | Optional: drivers pay the plan online. Webhook address: `https://direktcab.in/hooks/razorpay`, event `payment_link.paid` |

Without `SECRET`, `ADMIN_EMAIL`, `ADMIN_PASSWORD` and an https address the server does not start in real mode. This is on purpose.

### What the admin controls

- One driver: price, plan on or off, end date, payments, who sees the number, calendar, car details, papers, block, delete.
- The whole app: driver number (after booking, always, or the DirektCab number), calendar, calls, requests, new accounts, a message on the home screen.
- Aadhaar: drivers add a masked copy (first 8 digits hidden) and agree to it. After checking, use "Checked, delete copy". Ask a lawyer about the rules for keeping identity papers.
- Every change is written down under Activity.

### Calls inside the app

Customers and drivers call each other over the internet, free of charge. Numbers stay private until a trip is booked. The voice is encrypted and goes from phone to phone. When a mobile network blocks that, it goes through the `relay` service on your server.

- Open these ports in the firewall of your server: 80 and 443 (TCP), 3478 (TCP and UDP), 49160 to 49360 (UDP).
- Ringing while the app is closed needs Firebase (step 3) and works on Android. On an iPhone a normal message appears instead; real ringing there needs Apple CallKit, which is not built yet.
- Some phones (Xiaomi, Vivo, Oppo) stop apps in the background. Drivers should allow DirektCab to start by itself and turn off battery saving for it.
- In the Play Console, declare the app as a calling app for the full-screen permission (`USE_FULL_SCREEN_INTENT`), and explain the microphone service: it keeps a call going when the driver opens the map.

### Map services: please read

Without keys the server uses public OpenStreetMap servers. They are for testing only.

- Address search: https://operations.osmfoundation.org/policies/nominatim/ At most 1 request a second for the whole app, no search while typing, results must be kept, the credit must stay visible. The server follows these rules when you run one copy of it.
- Suggestions while typing: photon.komoot.io, free for fair use, without a promise that it is up. The server sends at most one question a second and keeps every answer. `PHOTON_URL=off` turns it off; the 6,875 towns in the app still work.
- Satellite pictures: Sentinel-2 cloudless by EOX, the 2016 layer (CC BY 4.0). It shows fields, rivers and towns, not single houses. The credit line must stay.
- Map pictures: https://operations.osmfoundation.org/policies/tiles/
- Routes: router.project-osrm.org is a demo server, not for a business.

## 3. Push messages (optional)

Make a Firebase project and add an Android app with the package name `com.direktcab.app`. Put its values in the GitHub variables `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_SENDER_ID` and `FIREBASE_PROJECT_ID`. Create a service account key and put it in `FCM_SERVICE_ACCOUNT` on the server. An iPhone app also needs its own Firebase app ID and an Apple push key.

## 4. Play Store

1. Make a signing key once and keep it safe: `keytool -genkey -v -keystore upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000`
2. Add it as GitHub secrets `KEYSTORE_BASE64` and `KEYSTORE_PASSWORD`. Without them the app has a test signature, which the Play Store refuses.
3. Privacy policy: `https://direktcab.in/privacy`. Account deletion: `https://direktcab.in/delete-account`. Both texts are drafts. Ask a lawyer.
4. Explain location use in the Play Console: the driver's car is shown to the customer during a ride, with a permanent notification (foreground service, type location).

## Work on the code

Server (Node 22.13+ and PostgreSQL 14+):

    cd server && npm install && cp .env.example .env && npm start
    TEST_DATABASE_URL=postgres://postgres:postgres@localhost:5432/dc_test npm test     # wipes that test database

App (Flutter 3.50):

    cd app && flutter pub get
    flutter run --dart-define=API_URL=http://10.0.2.2:3000        # Android emulator

iPhone builds need a Mac with Xcode: open `app/ios/Runner.xcworkspace`, choose your team, then `flutter build ipa`.

## Limits to know

- People sign up with name, mobile number, email and password. Nothing checks that the number or email is really theirs, so fake accounts are possible. Add a code by SMS before you grow.
- "Is it fair?" uses usual rates per km (in `server/src/actions.js`, `RATES`) until five drivers with the same kind of car have filled in their own. Check these rates for your area.
- WhatsApp's own live location cannot be started by another app. The app shares a live link instead.
- Phone numbers are not masked. They are shared after booking, or earlier if the driver allows it.
- UPI plan payments are checked by hand. Razorpay payments confirm themselves.
- Documents are stored in the database. Move them to file storage when you have many thousand drivers.
- The app is in English only.

City names: GeoNames (CC BY 4.0). Base map: Natural Earth (public domain). Font: Overpass (OFL). Icons: Phosphor (MIT). Maps: flutter_map and Leaflet. Calls: flutter_webrtc (MIT) and coturn.
