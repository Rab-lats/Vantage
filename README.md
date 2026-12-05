# Vantage

**AI-Driven Last-Mile Navigation for Large-Scale Public Events** — *Scan. Park. Sit.*

Capstone project, Computer Science and Engineering Department, Thapar Institute of Engineering and Technology (CPG 287).
Developed by Gurnoor (102303508) under the mentorship of Dr. Himanshu Gauttam.

Vantage is a native iOS app that takes an attendee from their ticket to their seat: the parking lot that serves their gate, live trusted gate status, and indoor 3D and AR guidance to the exact row and seat, without venue hardware.

## Features

- Google, guest and organiser sign-in (Firebase Authentication)
- Organiser console: events, centre-pin map picker for gates and parking, CSV bulk passes, QR and AR poster PDFs
- QR pass scanning (camera or photo) with server-checked claiming and e-mail auto-claim
- Gate-aware parking, MapKit walking routes, Apple Maps / Google Maps hand-off
- Trust-weighted live gate and parking status with organiser override and rerouting
- 3D venue builder on satellite imagery, 3D seat guide with Dijkstra routing
- 360° photo spheres and panoramas per gate and block
- AR walk to the seat, anchored at a printed QR gate poster (ARKit)

## Tech stack

SwiftUI (iOS 17+), MapKit, CoreLocation, AVFoundation, Vision, SceneKit, ARKit, CoreMotion, Core Image, Firebase Auth + Cloud Firestore (Spark plan), GoogleSignIn-iOS.

## Repository layout

| Path | Contents |
|---|---|
| `Vantage/` | SwiftUI source files |
| `firestore.rules` | Firestore security rules |
| `InfoPlist-Keys.xml` | Required Info.plist keys |
| `SETUP.md` | Xcode and Firebase setup steps |
| `sample/` | Sample attendee CSV for bulk import |
| `simulation/` | Python simulation of the trust, routing, projection and allocation algorithms |
| `docs/` | Project report and poster |

## Running it

1. Create an iOS App project in Xcode named `Vantage` and add the files in `Vantage/`.
2. Add the Firebase iOS SDK (FirebaseAuth, FirebaseFirestore) and GoogleSignIn via Swift Package Manager.
3. Add your own `GoogleService-Info.plist` from the Firebase console (not included in this repo).
4. Add the keys from `InfoPlist-Keys.xml` and the reversed client ID URL scheme.
5. Publish `firestore.rules` in the Firebase console.
6. Run on an iPhone (camera and ARKit need a real device).

See `SETUP.md` for details.
