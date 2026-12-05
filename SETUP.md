# Vantage + Firebase setup

## 1. Firebase console (console.firebase.google.com)
1. Add project → name it Vantage → Google Analytics off → Create.
2. Build → Authentication → Get started → Sign-in method → enable:
   - Google (pick a support email)
   - Anonymous
   - Email/Password
3. Build → Firestore Database → Create database → Production mode → location asia-south1 (Mumbai).
4. Firestore → Rules → paste firestore.rules from this folder → Publish.
5. Project settings (gear) → Your apps → iOS → bundle ID = exactly your Xcode bundle ID (e.g. com.shivam.vantage) → Register.
6. Download GoogleService-Info.plist (download it AFTER enabling Google in step 2).

## 2. Organizer account
1. Authentication → Users → Add user → organizer@tmc.thapar.edu / vantage123 → copy the User UID.
2. Firestore → Start collection → Collection ID: users → Document ID: paste that UID → fields:
   - name (string): TMC Organizer
   - email (string): organizer@tmc.thapar.edu
   - role (string): organizer

## 3. Xcode
1. Replace your Swift files with the ones in Vantage/ (all 11).
2. Drag GoogleService-Info.plist into the project (Copy items if needed, Vantage target ticked).
3. File → Add Package Dependencies:
   - https://github.com/firebase/firebase-ios-sdk → Up to Next Major → add FirebaseAuth and FirebaseFirestore to the Vantage target.
   - https://github.com/google/GoogleSignIn-iOS → add GoogleSignIn to the Vantage target.
4. Target → Info → URL Types → + → URL Schemes = REVERSED_CLIENT_ID value from GoogleService-Info.plist (starts with com.googleusercontent.apps.).
5. Keep the camera and location usage descriptions from before.
6. Build and run.

## 4. First run
1. Sign in as organizer (Demo Organizer Login) → avatar menu → Seed Demo Data. This writes the demo event, 4 pins, 3 passes and reviews to Firestore.
2. Sign out → Continue with Google on another phone or the same one → Scan Pass → Simulate Scan claims an unclaimed pass.
3. Live test: organizer phone → Assign Pass → show QR; attendee phone → scan it. The organizer's pass list flips to SCANNED live.

## 5. Live gate & parking status (Objective 3)
1. Firestore → Rules → replace with the updated firestore.rules → Publish (adds the statusReports rules).
2. Add LiveStatus.swift to Xcode with the other files (replace AppState, PassDetailMapView, OrganizerDashboardView too).
3. Demo:
   - Attendee opens a pass → Live Gate & Parking Status → Report → "Crowded" on their gate.
   - One verified pass holder alone is not enough (0.8 < 0.9 threshold) → shows "Unverified".
   - A second attendee reports the same → turns Verified → red reroute banner appears with the nearest clear gate.
   - Organizer → event → Live Status · Official Override → Set → "Closed" → overrides everyone instantly for 45 min.

Trust weights: organizer 1.0 · verified pass holder 0.8 · signed-in attendee 0.5 · guest 0.3,
multiplied by reputation (0.2–1.5: +0.1 per report agreeing with an organizer update, −0.25 per contradiction),
decaying with a 15-minute half-life. Only each user's latest report per pin counts; 5-minute cooldown per pin.
Firestore rules verify the author, guest flag, organizer role and pass ownership, so weights can't be spoofed.

## 6. Bulk passes from Excel / CSV
1. Publish the updated firestore.rules (email-linked tickets can only be claimed by that Google account).
2. Add BulkPasses.swift to Xcode (and replace AppState, Models, QRScannerView, OrganizerDashboardView).
3. Organizer → event → Bulk Import CSV / Auto-Generate:
   - Import CSV: columns name (required), email, section, row, seat, ticket_type, gate, parking.
     Excel: File → Save As → CSV UTF-8. Google Sheets: File → Download → CSV. Get the template from the same screen.
   - Auto-Generate: pick how many passes and which sections; seats are numbered automatically.
   - Blank gates are load-balanced across all gates; parking defaults to the lot nearest each pass's gate.
4. Export → QR Codes PDF (6 per A4 page, printable) and Pass List CSV.
5. Attendees whose email is in the CSV just sign in with Google — their ticket appears without scanning.

## 7. 3D Venue Builder + 3D Seat Guide (indoor block/seat navigation)
1. Publish the updated firestore.rules (adds /blueprints).
2. Add VenueBlueprint.swift, Venue3DView.swift, VenueBuilderView.swift; replace AppState, PassDetailMapView, OrganizerDashboardView.
3. Organizer → avatar → Seed Demo Data (now also seeds a 3D lawn layout for Interstellar).
4. Organizer → Interstellar → Edit 3D Venue Map:
   - Templates: Stadium Bowl / Auditorium-Hall / Open-Air Lawn, generated at the map centre (blocks, stage, aisles).
   - Or draw: Block / Stage / Walkway modes, tap corners on the satellite map, Finish.
   - Tap a block → Edit → link it to a ticket section, set rows and back-row height.
   - 3D Preview, then Save (stored permanently in Firestore, reused by every attendee).
5. Attendee → open pass → 3D Seat Guide:
   - 3D venue on real satellite imagery, your block glowing, animated route gate → walkway → block → row/seat,
     turn-by-turn steps, My Seat / Gate / Me / Overview camera buttons, live GPS dot when near the venue.

## 8. 360° photos & venue views (Spark plan, no billing)
1. Publish the updated firestore.rules (adds venuePhotos + venuePhotoBlobs).
2. Add VenuePhotos.swift; replace AppState, PassDetailMapView, OrganizerDashboardView, Venue3DView.
3. Organizer → Seed Demo Data → also creates two sample 360° views (Gate A and Lawn Block B).
4. Add photos: pass screen or organizer event page → Add Photo / 360° → pick location → choose image.
   - 2:1 photo sphere → interactive 360° (drag, pinch, or Motion On to look around by moving the phone)
   - iPhone Pano → scrollable panorama · anything else → zoomable photo
5. 3D Seat Guide shows orange floating markers at photo locations (tap to open) plus
   "360° from my block" / "360° at my gate" buttons.
Storage: images compressed to ≤700 KB and stored in Firestore (1 MiB doc limit), thumbnails ~30 KB,
full images downloaded on demand and cached on the phone. Free tier: 1 GiB stored, 10 GiB/month transfer.

## 9. AR Walk to My Seat (indoor navigation, replaces the old Locate My Seat)
1. Add ARNavigation.swift; replace PassDetailMapView and OrganizerDashboardView. No new permissions (camera is already declared).
2. Organizer → event → Print AR Gate Posters → one A4 QR poster per gate (vantage://anchor/<gate id>).
3. Attendee → pass → AR Walk to My Seat → scan the poster at the gate (or tap "I'm at Gate …").
   ARKit tracks every step from that anchor; the world is aligned to true north (gravityAndHeading),
   so the organizer's blueprint maps 1:1 onto the ground. Green floor arrows, a seat beacon,
   live "Turn left in 6 m" guidance, a north-up mini map with your blue dot, arrival detection.
4. If the compass is off (indoors, near steel), use Align Arrows to rotate the route.
Needs a real iPhone (not the Simulator) and a mapped 3D venue with the pass's section linked to a block.
