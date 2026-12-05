import Foundation
import SwiftUI
import CoreLocation
import Observation
import UIKit
import MapKit
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import GoogleSignIn

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let icon: String?
}

struct VantageStore {
    var events: [Event]
    var pins: [VenuePin]
    var passes: [Pass]
    var reviews: [Review]
    var blueprints: [VenueBlueprint]
}

struct DemoTemplate: Codable {
    var event: Event
    var pins: [VenuePin]
    var blueprint: VenueBlueprint?
    var savedAt: Date
}

struct UserProfile: Codable {
    var name: String
    var email: String
    var role: UserRole
}

private struct LocalPrefs: Codable {
    var isDarkMode: Bool
    var hasSeenLocationPrompt: Bool
    var photos: [CommunityPhoto]
}

private struct AuthInfo: Sendable {
    let uid: String
    let name: String?
    let email: String?
    let isAnonymous: Bool
}

enum ScanOutcome {
    case added(Pass)
    case alreadyYours(Pass)
    case claimedByOther
    case reservedForOther
    case notFound
    case failed(String)
}

enum AuthFlowError: LocalizedError {
    case missingClientID
    case noPresenter
    case missingToken
    case notOrganizer

    var errorDescription: String? {
        switch self {
        case .missingClientID:
            return "Google Sign-In isn't configured. Re-download GoogleService-Info.plist after enabling Google in Firebase."
        case .noPresenter:
            return "Couldn't open the Google sign-in screen."
        case .missingToken:
            return "Google didn't return a sign-in token. Try again."
        case .notOrganizer:
            return "This account isn't registered as an organizer."
        }
    }
}

@MainActor
@Observable
final class AppState {
    var events: [Event] = []
    var pins: [VenuePin] = []
    var passes: [Pass] = []
    var reviews: [Review] = []
    var statusReports: [StatusReport] = []
    var blueprints: [UUID: VenueBlueprint] = [:]
    var venuePhotos: [VenuePhoto] = []
    var pastEvents: [PastEvent] = DemoData.pastEvents
    var photos: [CommunityPhoto] = []
    var currentUser: AppUser?
    var isAuthResolving = true
    var isDarkMode = false
    var hasSeenLocationPrompt = false
    var toast: ToastMessage?

    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var listeners: [ListenerRegistration] = []
    @ObservationIgnored private var authHandle: AuthStateDidChangeListenerHandle?
    @ObservationIgnored private var venueImageCache: [UUID: UIImage] = [:]

    private static let prefsKey = "vantage.local.v2"

    private var db: Firestore { Firestore.firestore() }

    init() {
        loadLocal()
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let info = user.map { AuthInfo(uid: $0.uid, name: $0.displayName, email: $0.email, isAnonymous: $0.isAnonymous) }
            Task { @MainActor in
                await self?.handleAuthChange(info)
            }
        }
    }

    private func loadLocal() {
        guard let data = UserDefaults.standard.data(forKey: Self.prefsKey),
              let prefs = try? JSONDecoder().decode(LocalPrefs.self, from: data) else { return }
        isDarkMode = prefs.isDarkMode
        hasSeenLocationPrompt = prefs.hasSeenLocationPrompt
        photos = prefs.photos
    }

    func save() {
        let prefs = LocalPrefs(isDarkMode: isDarkMode, hasSeenLocationPrompt: hasSeenLocationPrompt, photos: photos)
        guard let data = try? JSONEncoder().encode(prefs) else { return }
        UserDefaults.standard.set(data, forKey: Self.prefsKey)
    }

    func showToast(_ text: String, icon: String? = "checkmark.circle.fill") {
        toastTask?.cancel()
        toast = ToastMessage(text: text, icon: icon)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private func handleAuthChange(_ info: AuthInfo?) async {
        stopListeners()
        guard let info else {
            currentUser = nil
            events = []
            pins = []
            passes = []
            reviews = []
            statusReports = []
            blueprints = [:]
            venuePhotos = []
            isAuthResolving = false
            return
        }

        let ref = db.collection("users").document(info.uid)
        do {
            let snapshot = try await ref.getDocument()
            let profile: UserProfile
            if snapshot.exists, let existing = try? snapshot.data(as: UserProfile.self) {
                profile = existing
            } else {
                let fallbackName = info.email?.components(separatedBy: "@").first?.capitalized ?? "Attendee"
                profile = UserProfile(
                    name: info.isAnonymous ? "Guest User" : (info.name ?? fallbackName),
                    email: info.isAnonymous ? "Browsing as guest" : (info.email ?? ""),
                    role: .attendee
                )
                try ref.setData(from: profile)
            }
            currentUser = AppUser(uid: info.uid, name: profile.name, email: profile.email, role: profile.role, isGuest: info.isAnonymous)
        } catch {
            currentUser = AppUser(uid: info.uid, name: info.name ?? "Attendee", email: info.email ?? "", role: .attendee, isGuest: info.isAnonymous)
            showToast("Offline — showing cached data", icon: "wifi.slash")
        }

        isAuthResolving = false
        if let currentUser {
            startListeners(for: currentUser)
            await autoClaimPasses(for: currentUser)
        }
    }

    private func autoClaimPasses(for user: AppUser) async {
        guard user.role == .attendee, !user.isGuest, user.email.contains("@") else { return }
        let email = user.email.lowercased()
        do {
            let snapshot = try await db.collection("passes").whereField("holderEmail", isEqualTo: email).getDocuments()
            var claimed = 0
            for document in snapshot.documents {
                guard var pass = try? document.data(as: Pass.self), pass.ownerUid == nil else { continue }
                try await document.reference.updateData(["ownerUid": user.uid, "inWallet": true])
                pass.ownerUid = user.uid
                pass.inWallet = true
                upsertLocal(pass)
                claimed += 1
            }
            if claimed > 0 {
                showToast("\(claimed) ticket\(claimed == 1 ? "" : "s") found for \(email)", icon: "ticket.fill")
            }
        } catch {
            return
        }
    }

    private func startListeners(for user: AppUser) {
        listeners.append(listen(db.collection("events")) { [weak self] (items: [Event]) in
            self?.events = items
        })
        listeners.append(listen(db.collection("pins")) { [weak self] (items: [VenuePin]) in
            self?.pins = items
        })
        listeners.append(listen(db.collection("reviews")) { [weak self] (items: [Review]) in
            self?.reviews = items
        })
        listeners.append(listen(db.collection("venuePhotos")) { [weak self] (items: [VenuePhoto]) in
            self?.venuePhotos = items
        })
        listeners.append(listen(db.collection("blueprints")) { [weak self] (items: [VenueBlueprint]) in
            self?.blueprints = Dictionary(items.map { ($0.eventId, $0) }, uniquingKeysWith: { first, _ in first })
        })
        let statusQuery = db.collection("statusReports").order(by: "createdAt", descending: true).limit(to: 300)
        listeners.append(listen(statusQuery) { [weak self] (items: [StatusReport]) in
            self?.statusReports = items
        })
        let passQuery: Query = user.role == .organizer
            ? db.collection("passes")
            : db.collection("passes").whereField("ownerUid", isEqualTo: user.uid)
        listeners.append(listen(passQuery) { [weak self] (items: [Pass]) in
            self?.passes = items
        })
    }

    private func listen<T: Decodable>(_ query: Query, _ apply: @escaping @MainActor ([T]) -> Void) -> ListenerRegistration {
        query.addSnapshotListener { snapshot, error in
            guard let snapshot, error == nil else { return }
            let items = snapshot.documents.compactMap { try? $0.data(as: T.self) }
            Task { @MainActor in
                apply(items)
            }
        }
    }

    private func stopListeners() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
    }

    func signInWithGoogle() async throws {
        guard let clientID = FirebaseApp.app()?.options.clientID else { throw AuthFlowError.missingClientID }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        guard let presenter = Self.topViewController() else { throw AuthFlowError.noPresenter }
        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
        guard let idToken = result.user.idToken?.tokenString else { throw AuthFlowError.missingToken }
        let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: result.user.accessToken.tokenString)
        _ = try await Auth.auth().signIn(with: credential)
        showToast("Signed in as \(result.user.profile?.name ?? "Google user")", icon: "person.crop.circle.badge.checkmark")
    }

    func continueAsGuest() async throws {
        _ = try await Auth.auth().signInAnonymously()
        showToast("Continuing as guest", icon: "person.crop.circle")
    }

    func signInOrganizer(email: String, password: String) async throws {
        let result = try await Auth.auth().signIn(withEmail: email, password: password)
        let snapshot = try await db.collection("users").document(result.user.uid).getDocument()
        let role = (try? snapshot.data(as: UserProfile.self))?.role
        guard role == .organizer else {
            try? Auth.auth().signOut()
            throw AuthFlowError.notOrganizer
        }
        showToast("Organizer console unlocked", icon: "person.badge.key.fill")
    }

    func demoOrganizerLogin() async throws {
        try await signInOrganizer(email: DemoData.organizerEmail, password: DemoData.organizerPassword)
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    func setDarkMode(_ enabled: Bool) {
        isDarkMode = enabled
        save()
        showToast(enabled ? "Dark mode on" : "Dark mode off", icon: enabled ? "moon.fill" : "sun.max.fill")
    }

    func toggleDarkMode() {
        setDarkMode(!isDarkMode)
    }

    func markLocationPromptSeen() {
        hasSeenLocationPrompt = true
        save()
    }

    var sortedEvents: [Event] {
        events.sorted { $0.date < $1.date }
    }

    func event(id: UUID) -> Event? {
        events.first { $0.id == id }
    }

    func pass(id: UUID) -> Pass? {
        passes.first { $0.id == id }
    }

    func pin(id: UUID?) -> VenuePin? {
        guard let id else { return nil }
        return pins.first { $0.id == id }
    }

    func pins(for eventID: UUID, kind: PinKind? = nil) -> [VenuePin] {
        pins.filter { pin in
            pin.eventId == eventID && (kind == nil || pin.kind == kind)
        }
    }

    func passes(for eventID: UUID) -> [Pass] {
        passes.filter { $0.eventId == eventID }.sorted { $0.createdAt > $1.createdAt }
    }

    var walletPasses: [Pass] {
        guard let uid = currentUser?.uid else { return [] }
        return passes.filter { $0.ownerUid == uid }.sorted { first, second in
            let firstDate = event(id: first.eventId)?.date ?? .distantFuture
            let secondDate = event(id: second.eventId)?.date ?? .distantFuture
            if firstDate == secondDate {
                return first.createdAt < second.createdAt
            }
            return firstDate < secondDate
        }
    }

    private func write(_ failureMessage: String, _ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            showToast(failureMessage, icon: "exclamationmark.triangle.fill")
        }
    }

    private func commit(_ batch: WriteBatch, failureMessage: String) {
        Task {
            do {
                try await batch.commit()
            } catch {
                showToast(failureMessage, icon: "exclamationmark.triangle.fill")
            }
        }
    }

    private func upsertLocal(_ pass: Pass) {
        if let index = passes.firstIndex(where: { $0.id == pass.id }) {
            passes[index] = pass
        } else {
            passes.append(pass)
        }
    }

    func upsertEvent(_ event: Event) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.append(event)
        }
        write("Couldn't save event") {
            try db.collection("events").document(event.id.uuidString).setData(from: event)
        }
    }

    func deleteEvent(id: UUID) {
        let batch = db.batch()
        batch.deleteDocument(db.collection("events").document(id.uuidString))
        pins.filter { $0.eventId == id }.forEach { batch.deleteDocument(db.collection("pins").document($0.id.uuidString)) }
        passes.filter { $0.eventId == id }.forEach { batch.deleteDocument(db.collection("passes").document($0.passId)) }
        reviews.filter { $0.targetId == id.uuidString }.forEach { batch.deleteDocument(db.collection("reviews").document($0.id.uuidString)) }
        statusReports.filter { $0.eventId == id }.forEach { batch.deleteDocument(db.collection("statusReports").document($0.id.uuidString)) }
        statusReports.removeAll { $0.eventId == id }
        batch.deleteDocument(db.collection("blueprints").document(id.uuidString))
        blueprints[id] = nil
        venuePhotos.filter { $0.eventId == id }.forEach {
            batch.deleteDocument(db.collection("venuePhotos").document($0.id.uuidString))
            batch.deleteDocument(db.collection("venuePhotoBlobs").document($0.id.uuidString))
        }
        venuePhotos.removeAll { $0.eventId == id }
        events.removeAll { $0.id == id }
        pins.removeAll { $0.eventId == id }
        passes.removeAll { $0.eventId == id }
        reviews.removeAll { $0.targetId == id.uuidString }
        photos.removeAll { $0.eventId == id }
        save()
        commit(batch, failureMessage: "Couldn't delete event")
    }

    @discardableResult
    func addPin(eventID: UUID, name: String, kind: PinKind, coordinate: CLLocationCoordinate2D, address: String) -> VenuePin {
        let pin = VenuePin(eventId: eventID, name: name, kind: kind, point: GeoPoint(coordinate), address: address)
        pins.append(pin)
        write("Couldn't save pin") {
            try db.collection("pins").document(pin.id.uuidString).setData(from: pin)
        }
        return pin
    }

    func deletePin(id: UUID) {
        let batch = db.batch()
        batch.deleteDocument(db.collection("pins").document(id.uuidString))
        pins.removeAll { $0.id == id }
        for index in passes.indices where passes[index].parkingPinId == id || passes[index].gatePinId == id {
            var fields: [String: Any] = [:]
            if passes[index].parkingPinId == id {
                passes[index].parkingPinId = nil
                fields["parkingPinId"] = FieldValue.delete()
            }
            if passes[index].gatePinId == id {
                passes[index].gatePinId = nil
                fields["gatePinId"] = FieldValue.delete()
            }
            batch.updateData(fields, forDocument: db.collection("passes").document(passes[index].passId))
        }
        commit(batch, failureMessage: "Couldn't delete pin")
    }

    func suggestedPinName(eventID: UUID, kind: PinKind) -> String {
        let count = pins(for: eventID, kind: kind).count
        switch kind {
        case .parking:
            return "Parking Lot P\(count + 1)"
        case .gate:
            let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
            return "Gate \(letters[count % letters.count])"
        }
    }

    @discardableResult
    func createPass(eventID: UUID, holderName: String, section: String, row: String, seat: String, ticketType: String, parkingPinID: UUID?, gatePinID: UUID?, theme: PassTheme) -> Pass {
        let pass = Pass(
            passId: generatePassID(for: eventID),
            eventId: eventID,
            holderName: holderName,
            section: section,
            row: row,
            seat: seat,
            ticketType: ticketType,
            parkingPinId: parkingPinID,
            gatePinId: gatePinID,
            theme: theme,
            inWallet: false,
            createdAt: Date()
        )
        passes.append(pass)
        write("Couldn't save pass") {
            try db.collection("passes").document(pass.passId).setData(from: pass)
        }
        return pass
    }

    func createPasses(eventID: UUID, drafts: [PassDraft]) async -> Int {
        var created: [Pass] = []
        for draft in drafts {
            let pass = Pass(
                passId: generatePassID(for: eventID),
                eventId: eventID,
                holderName: draft.holderName,
                section: draft.section,
                row: draft.row,
                seat: draft.seat,
                ticketType: draft.ticketType,
                parkingPinId: draft.parkingPinId,
                gatePinId: draft.gatePinId,
                theme: draft.theme,
                inWallet: false,
                createdAt: Date(),
                ownerUid: nil,
                holderEmail: draft.holderEmail?.lowercased()
            )
            passes.append(pass)
            created.append(pass)
        }
        do {
            for start in stride(from: 0, to: created.count, by: 400) {
                let batch = db.batch()
                for pass in created[start..<min(start + 400, created.count)] {
                    try batch.setData(from: pass, forDocument: db.collection("passes").document(pass.passId))
                }
                try await batch.commit()
            }
            showToast("\(created.count) passes created", icon: "qrcode")
            return created.count
        } catch {
            let ids = Set(created.map(\.id))
            passes.removeAll { ids.contains($0.id) }
            showToast("Bulk create failed: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return 0
        }
    }

    func generatePassID(for eventID: UUID) -> String {
        let name = event(id: eventID)?.name ?? "PASS"
        let letters = String(name.uppercased().filter { $0.isASCII && $0.isLetter })
        let prefix = String(letters.prefix(4)).padding(toLength: 4, withPad: "X", startingAt: 0)
        var candidate = ""
        repeat {
            candidate = "VTG-\(prefix)-\(String(format: "%04d", Int.random(in: 0...9999)))"
        } while passes.contains { $0.passId == candidate }
        return candidate
    }

    func deletePass(id: UUID) {
        guard let pass = pass(id: id) else { return }
        passes.removeAll { $0.id == id }
        Task {
            do {
                try await db.collection("passes").document(pass.passId).delete()
            } catch {
                showToast("Couldn't revoke pass", icon: "exclamationmark.triangle.fill")
            }
        }
    }

    func removeFromWallet(id: UUID) {
        guard let index = passes.firstIndex(where: { $0.id == id }) else { return }
        let passID = passes[index].passId
        passes[index].ownerUid = nil
        passes[index].inWallet = false
        Task {
            do {
                try await db.collection("passes").document(passID).updateData([
                    "ownerUid": FieldValue.delete(),
                    "inWallet": false
                ])
                showToast("Removed from wallet", icon: "trash.fill")
            } catch {
                showToast("Couldn't remove pass", icon: "exclamationmark.triangle.fill")
            }
        }
    }

    func resolveScan(_ payload: String) async -> ScanOutcome {
        guard let uid = currentUser?.uid else { return .failed("Sign in first") }
        let passID = normalizedPassID(from: payload)
        guard !passID.isEmpty, !passID.contains("/") else { return .notFound }
        let ref = db.collection("passes").document(passID)
        do {
            let snapshot = try await ref.getDocument()
            guard snapshot.exists, var pass = try? snapshot.data(as: Pass.self) else { return .notFound }
            if pass.ownerUid == uid {
                upsertLocal(pass)
                return .alreadyYours(pass)
            }
            if pass.ownerUid != nil {
                return .claimedByOther
            }
            if let reservedEmail = pass.holderEmail, !reservedEmail.isEmpty,
               reservedEmail.lowercased() != currentUser?.email.lowercased() {
                return .reservedForOther
            }
            try await ref.updateData(["ownerUid": uid, "inWallet": true])
            pass.ownerUid = uid
            pass.inWallet = true
            upsertLocal(pass)
            return .added(pass)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func simulateScan() async -> ScanOutcome {
        guard let uid = currentUser?.uid else { return .failed("Sign in first") }
        do {
            let snapshot = try await db.collection("passes").getDocuments()
            let all = snapshot.documents.compactMap { try? $0.data(as: Pass.self) }
            guard let target = all.first(where: { $0.ownerUid == nil }) ?? all.first(where: { $0.ownerUid == uid }) else {
                return .notFound
            }
            return await resolveScan(target.passId)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func normalizedPassID(from payload: String) -> String {
        var value = payload.trimmed
        if let range = value.range(of: "vantage://pass/", options: .caseInsensitive) {
            value = String(value[range.upperBound...])
        }
        return value.uppercased()
    }

    func reviews(for targetID: String) -> [Review] {
        reviews.filter { $0.targetId == targetID }.sorted { $0.createdAt > $1.createdAt }
    }

    func addReview(targetID: String, rating: Int, text: String) {
        guard let user = currentUser else { return }
        let body = text.trimmed.isEmpty ? "Great event overall!" : text.trimmed
        let review = Review(targetId: targetID, authorName: user.name, rating: rating, text: body, createdAt: Date(), authorUid: user.uid)
        reviews.append(review)
        write("Couldn't post review") {
            try db.collection("reviews").document(review.id.uuidString).setData(from: review)
        }
    }

    func hasReviewed(targetID: String) -> Bool {
        guard let uid = currentUser?.uid else { return false }
        return reviews.contains { $0.targetId == targetID && $0.authorUid == uid }
    }

    var myReviews: [Review] {
        guard let uid = currentUser?.uid else { return [] }
        return reviews.filter { $0.authorUid == uid }
    }

    func resetDemoData() {
        guard currentUser?.role == .organizer else {
            showToast("Only organizers can reset data", icon: "lock.fill")
            return
        }
        showToast("Finding Iconic Boys Hostel on Apple Maps…", icon: "magnifyingglass")
        Task {
            if let template = try? await db.collection("config").document("demoTemplate").getDocument(as: DemoTemplate.self) {
                seedDemo(DemoData.makeStore(template: template))
                return
            }
            let center = await DemoData.resolveVenue()
            seedDemo(DemoData.makeStore(center: center))
        }
    }

    func saveDemoTemplate(eventID: UUID) async {
        guard currentUser?.role == .organizer, let event = event(id: eventID) else { return }
        let template = DemoTemplate(event: event, pins: pins(for: eventID), blueprint: blueprint(for: eventID), savedAt: Date())
        do {
            let data = try Firestore.Encoder().encode(template)
            try await db.collection("config").document("demoTemplate").setData(data)
            showToast("Saved as demo default — Seed Demo Data will use this layout", icon: "pin.fill")
        } catch {
            showToast("Couldn't save demo default: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
        }
    }

    func clearDemoTemplate() async {
        try? await db.collection("config").document("demoTemplate").delete()
        showToast("Demo default cleared", icon: "arrow.uturn.backward")
    }

    private func seedDemo(_ store: VantageStore) {
        let batch = db.batch()
        events.forEach { batch.deleteDocument(db.collection("events").document($0.id.uuidString)) }
        pins.forEach { batch.deleteDocument(db.collection("pins").document($0.id.uuidString)) }
        passes.forEach { batch.deleteDocument(db.collection("passes").document($0.passId)) }
        reviews.forEach { batch.deleteDocument(db.collection("reviews").document($0.id.uuidString)) }
        statusReports.forEach { batch.deleteDocument(db.collection("statusReports").document($0.id.uuidString)) }
        blueprints.keys.forEach { batch.deleteDocument(db.collection("blueprints").document($0.uuidString)) }
        venuePhotos.forEach {
            batch.deleteDocument(db.collection("venuePhotos").document($0.id.uuidString))
            batch.deleteDocument(db.collection("venuePhotoBlobs").document($0.id.uuidString))
        }
        do {
            for event in store.events {
                try batch.setData(from: event, forDocument: db.collection("events").document(event.id.uuidString))
            }
            for pin in store.pins {
                try batch.setData(from: pin, forDocument: db.collection("pins").document(pin.id.uuidString))
            }
            for pass in store.passes {
                try batch.setData(from: pass, forDocument: db.collection("passes").document(pass.passId))
            }
            for review in store.reviews {
                try batch.setData(from: review, forDocument: db.collection("reviews").document(review.id.uuidString))
            }
            for blueprint in store.blueprints {
                try batch.setData(from: blueprint, forDocument: db.collection("blueprints").document(blueprint.eventId.uuidString))
            }
        } catch {
            showToast("Couldn't prepare demo data", icon: "exclamationmark.triangle.fill")
            return
        }
        Task {
            do {
                try await batch.commit()
                await seedSamplePhotos(from: store)
                showToast("Demo data seeded to Firestore", icon: "arrow.counterclockwise")
            } catch {
                showToast("Seeding failed: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            }
        }
    }

    func venuePhotos(for eventID: UUID) -> [VenuePhoto] {
        venuePhotos.filter { $0.eventId == eventID }.sorted { $0.createdAt > $1.createdAt }
    }

    func canDelete(_ photo: VenuePhoto) -> Bool {
        guard let user = currentUser else { return false }
        return user.role == .organizer || photo.authorUid == user.uid
    }

    func photoAnchors(eventID: UUID, pass: Pass?) -> [PhotoAnchorOption] {
        var options: [PhotoAnchorOption] = []
        let anchorPins: [VenuePin]
        if let pass {
            anchorPins = [pin(id: pass.gatePinId), pin(id: pass.parkingPinId)].compactMap { $0 }
        } else {
            anchorPins = pins(for: eventID)
        }
        for item in anchorPins {
            options.append(PhotoAnchorOption(
                id: "pin-\(item.id.uuidString)",
                type: .pin,
                anchorId: item.id.uuidString,
                name: item.name,
                category: item.kind == .gate ? .gates : .parking,
                icon: item.kind.systemImage
            ))
        }
        if let layout = blueprint(for: eventID) {
            var zones = layout.zones
            if let pass {
                let target = VenueRouter.targetZone(for: pass, in: layout)?.id
                zones = zones.filter { $0.kind == .stage || $0.id == target }
            }
            for zone in zones {
                options.append(PhotoAnchorOption(
                    id: "zone-\(zone.id.uuidString)",
                    type: .zone,
                    anchorId: zone.id.uuidString,
                    name: zone.kind == .stage ? zone.name : "View from \(zone.name)",
                    category: .seats,
                    icon: zone.kind == .stage ? "theatermasks" : "chair.fill"
                ))
            }
        } else if let pass {
            options.append(PhotoAnchorOption(id: "section-\(pass.section)", type: .venue, anchorId: pass.section, name: "View from \(pass.section)", category: .seats, icon: "chair.fill"))
        }
        options.append(PhotoAnchorOption(id: "food", type: .venue, anchorId: "food", name: "Food Counters", category: .food, icon: "fork.knife"))
        return options
    }

    func uploadVenuePhoto(eventID: UUID, anchor: PhotoAnchorOption, caption: String, prepared: PreparedPhoto) async -> Bool {
        guard let user = currentUser else { return false }
        let photo = VenuePhoto(
            eventId: eventID,
            anchorType: anchor.type,
            anchorId: anchor.anchorId,
            anchorName: anchor.name,
            category: anchor.category,
            format: prepared.format,
            caption: caption.trimmed,
            authorUid: user.uid,
            authorName: user.name,
            isOrganizer: user.role == .organizer,
            width: prepared.width,
            height: prepared.height,
            thumbnail: prepared.thumbnail,
            createdAt: Date()
        )
        return await storeVenuePhoto(photo, data: prepared.full)
    }

    private func storeVenuePhoto(_ photo: VenuePhoto, data: Data) async -> Bool {
        do {
            let batch = db.batch()
            batch.setData(try Firestore.Encoder().encode(photo), forDocument: db.collection("venuePhotos").document(photo.id.uuidString))
            batch.setData(try Firestore.Encoder().encode(VenuePhotoBlob(authorUid: photo.authorUid, data: data)), forDocument: db.collection("venuePhotoBlobs").document(photo.id.uuidString))
            try await batch.commit()
            venueImageCache[photo.id] = UIImage(data: data)
            if !venuePhotos.contains(where: { $0.id == photo.id }) {
                venuePhotos.append(photo)
            }
            return true
        } catch {
            showToast("Upload failed: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    func deleteVenuePhoto(_ photo: VenuePhoto) async {
        let batch = db.batch()
        batch.deleteDocument(db.collection("venuePhotos").document(photo.id.uuidString))
        batch.deleteDocument(db.collection("venuePhotoBlobs").document(photo.id.uuidString))
        venuePhotos.removeAll { $0.id == photo.id }
        venueImageCache[photo.id] = nil
        try? FileManager.default.removeItem(at: Self.venueCacheDirectory.appendingPathComponent("\(photo.id.uuidString).jpg"))
        do {
            try await batch.commit()
            showToast("Photo removed", icon: "trash.fill")
        } catch {
            showToast("Couldn't remove photo", icon: "exclamationmark.triangle.fill")
        }
    }

    func venueImage(for photo: VenuePhoto) async -> UIImage? {
        if let cached = venueImageCache[photo.id] {
            return cached
        }
        let url = Self.venueCacheDirectory.appendingPathComponent("\(photo.id.uuidString).jpg")
        if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            venueImageCache[photo.id] = image
            return image
        }
        do {
            let snapshot = try await db.collection("venuePhotoBlobs").document(photo.id.uuidString).getDocument()
            let blob = try snapshot.data(as: VenuePhotoBlob.self)
            guard let image = UIImage(data: blob.data) else { return nil }
            try? FileManager.default.createDirectory(at: Self.venueCacheDirectory, withIntermediateDirectories: true)
            try? blob.data.write(to: url)
            venueImageCache[photo.id] = image
            return image
        } catch {
            return nil
        }
    }

    static var venueCacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VantageVenuePhotos", isDirectory: true)
    }

    private func seedSamplePhotos(from store: VantageStore) async {
        guard let user = currentUser, let event = store.events.first else { return }

        func make(title: String, subtitle: String, accent: UIColor, isGate: Bool, type: PhotoAnchorType, anchorId: String, anchorName: String, category: PhotoCategory, caption: String) -> (VenuePhoto, Data)? {
            let image = SamplePanorama.render(title: title, subtitle: subtitle, accent: accent, isGate: isGate)
            guard let jpeg = image.jpegData(compressionQuality: 0.85), let prepared = PhotoPrep.prepare(jpeg) else { return nil }
            let photo = VenuePhoto(
                eventId: event.id,
                anchorType: type,
                anchorId: anchorId,
                anchorName: anchorName,
                category: category,
                format: prepared.format,
                caption: caption,
                authorUid: user.uid,
                authorName: user.name,
                isOrganizer: user.role == .organizer,
                width: prepared.width,
                height: prepared.height,
                thumbnail: prepared.thumbnail,
                createdAt: Date()
            )
            return (photo, prepared.full)
        }

        var samples: [(VenuePhoto, Data)] = []
        if let gate = store.pins.first(where: { $0.kind == .gate }),
           let sample = make(title: gate.name, subtitle: "Entrance · sample 360° view", accent: UIColor(hex: 0x22A34E), isGate: true, type: .pin, anchorId: gate.id.uuidString, anchorName: gate.name, category: .gates, caption: "Sample 360° of the entrance — replace it with a real photo sphere.") {
            samples.append(sample)
        }
        if let layout = store.blueprints.first,
           let zone = layout.zones.first(where: { $0.sectionName == "Lawn Block B" }) ?? layout.zones.first(where: { $0.kind == .block }),
           let sample = make(title: "View from \(zone.name)", subtitle: "Sample 360° seat view", accent: UIColor(hex: 0x5B7CFF), isGate: false, type: .zone, anchorId: zone.id.uuidString, anchorName: "View from \(zone.name)", category: .seats, caption: "Sample view towards the screen from this block.") {
            samples.append(sample)
        }
        for (photo, data) in samples {
            _ = await storeVenuePhoto(photo, data: data)
        }
    }

    func blueprint(for eventID: UUID) -> VenueBlueprint? {
        blueprints[eventID]
    }

    func saveBlueprint(_ blueprint: VenueBlueprint) async -> Bool {
        let previous = blueprints[blueprint.eventId]
        blueprints[blueprint.eventId] = blueprint
        do {
            let data = try Firestore.Encoder().encode(blueprint)
            try await db.collection("blueprints").document(blueprint.eventId.uuidString).setData(data)
            showToast("3D venue saved — attendees can now use the 3D Seat Guide", icon: "cube.transparent.fill")
            return true
        } catch {
            blueprints[blueprint.eventId] = previous
            showToast("Couldn't save venue: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    func status(for pin: VenuePin) -> PinStatus {
        StatusEngine.status(for: pin.id, reports: statusReports)
    }

    func trustTier(for eventID: UUID) -> (label: String, weight: Double) {
        guard let user = currentUser else { return ("Signed out", 0) }
        if user.role == .organizer {
            return ("Official organizer", 1.0)
        }
        let reputation = StatusEngine.reputation(for: user.uid, in: statusReports)
        if walletPasses.contains(where: { $0.eventId == eventID }) {
            return ("Verified pass holder", 0.8 * reputation)
        }
        if user.isGuest {
            return ("Guest", 0.3 * reputation)
        }
        return ("Signed-in attendee", 0.5 * reputation)
    }

    func cooldownRemaining(for pinID: UUID) -> TimeInterval? {
        guard let user = currentUser, user.role != .organizer else { return nil }
        guard let last = statusReports.filter({ $0.pinId == pinID && $0.authorUid == user.uid }).map(\.createdAt).max() else { return nil }
        let remaining = StatusEngine.cooldown - Date().timeIntervalSince(last)
        return remaining > 0 ? remaining : nil
    }

    func submitStatus(pin: VenuePin, level: StatusLevel) async -> Bool {
        guard let user = currentUser else { return false }
        if cooldownRemaining(for: pin.id) != nil {
            showToast("Please wait before reporting again", icon: "clock")
            return false
        }
        let isOrganizer = user.role == .organizer
        let passID = isOrganizer ? nil : walletPasses.first { $0.eventId == pin.eventId }?.passId
        let report = StatusReport(
            eventId: pin.eventId,
            pinId: pin.id,
            level: level,
            authorUid: user.uid,
            authorName: user.name,
            isOrganizer: isOrganizer,
            isGuest: user.isGuest,
            passId: passID,
            createdAt: Date()
        )
        statusReports.insert(report, at: 0)
        do {
            let data = try Firestore.Encoder().encode(report)
            try await db.collection("statusReports").document(report.id.uuidString).setData(data)
            if isOrganizer {
                showToast("Official: \(pin.name) is \(level.title(for: pin.kind))", icon: "checkmark.seal.fill")
            } else {
                showToast("Thanks! Report weighted ×\(String(format: "%.2f", trustTier(for: pin.eventId).weight))", icon: "antenna.radiowaves.left.and.right")
            }
            return true
        } catch {
            statusReports.removeAll { $0.id == report.id }
            showToast("Report failed: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    func photos(for eventID: UUID, category: PhotoCategory) -> [CommunityPhoto] {
        photos.filter { $0.eventId == eventID && $0.category == category }.sorted { $0.createdAt > $1.createdAt }
    }

    func addPhoto(eventID: UUID, category: PhotoCategory, data: Data) -> Bool {
        guard let original = UIImage(data: data) else { return false }
        let longest = max(original.size.width, original.size.height)
        let scale = longest > 1200 ? 1200 / longest : 1
        let target = CGSize(width: original.size.width * scale, height: original.size.height * scale)
        let image = original.preparingThumbnail(of: target) ?? original
        guard let jpeg = image.jpegData(compressionQuality: 0.75) else { return false }
        let fileName = "\(UUID().uuidString).jpg"
        do {
            try FileManager.default.createDirectory(at: Self.photoDirectory, withIntermediateDirectories: true)
            try jpeg.write(to: Self.photoDirectory.appendingPathComponent(fileName))
        } catch {
            return false
        }
        photos.append(CommunityPhoto(eventId: eventID, category: category, fileName: fileName, createdAt: Date()))
        save()
        return true
    }

    func image(for photo: CommunityPhoto) -> UIImage? {
        UIImage(contentsOfFile: Self.photoDirectory.appendingPathComponent(photo.fileName).path)
    }

    static var photoDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VantagePhotos", isDirectory: true)
    }
}

@MainActor
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    var location: CLLocation?
    var authorization: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        authorization = manager.authorizationStatus
        if isAuthorized {
            manager.startUpdatingLocation()
        }
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    func requestPermission() {
        if authorization == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if isAuthorized {
            manager.startUpdatingLocation()
        }
    }

    func distance(to coordinate: CLLocationCoordinate2D) -> Double? {
        guard let location else { return nil }
        return Geo.haversineMeters(location.coordinate, coordinate)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if self.isAuthorized {
                self.manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let coordinate = latest.coordinate
        let accuracy = latest.horizontalAccuracy
        Task { @MainActor in
            self.location = CLLocation(
                coordinate: coordinate,
                altitude: 0,
                horizontalAccuracy: accuracy,
                verticalAccuracy: -1,
                timestamp: Date()
            )
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

enum DemoData {
    static let defaultVenue = GeoPoint(latitude: 30.35640, longitude: 76.36470)
    static let organizerEmail = "organizer@tmc.thapar.edu"
    static let organizerPassword = "vantage123"

    static let pastEvents = [
        PastEvent(id: "ev-inception", title: "Inception", subtitle: "Sci-Fi Classics Night", venue: "CP 67", date: makeDate(2026, 3, 12, 19, 0), rating: 4.5, theme: .cosmic),
        PastEvent(id: "ev-jurassic", title: "Jurassic Park", subtitle: "90s Throwback Screening", venue: "Omaxe Patiala", date: makeDate(2026, 2, 2, 18, 30), rating: 4.8, theme: .emerald),
        PastEvent(id: "ev-shining", title: "The Shining", subtitle: "Horror Classics", venue: "OAT", date: makeDate(2025, 10, 28, 23, 0), rating: 4.2, theme: .crimson)
    ]

    static let venueQueries = [
        "Iconic Boys Hostel (M- Hostel)",
        "Iconic Boys Hostel Thapar Patiala",
        "M- Hostel Thapar Patiala",
        "Anantam Hall, Thapar Institute of Engineering and Technology, Patiala",
        "Anantam Hall Patiala",
        "Hostel M, Thapar Institute of Engineering and Technology, Patiala"
    ]

    static func resolveVenue() async -> GeoPoint {
        for query in venueQueries {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = MKCoordinateRegion(center: defaultVenue.coordinate, latitudinalMeters: 4000, longitudinalMeters: 4000)
            guard let response = try? await MKLocalSearch(request: request).start() else { continue }
            let candidates = response.mapItems.filter {
                Geo.haversineMeters($0.placemark.coordinate, defaultVenue.coordinate) < 2500
            }
            let preferred = candidates.first { item in
                let name = (item.name ?? "").lowercased()
                return name.contains("iconic boys") || name.contains("m- hostel") || name.contains("m-hostel") || name.contains("anantam") || name.contains("hostel m")
            }
            if let preferred {
                return GeoPoint(preferred.placemark.coordinate)
            }
        }
        return defaultVenue
    }

    static func offset(_ center: GeoPoint, north: Double, east: Double) -> GeoPoint {
        let latitude = center.latitude + north / 110_574
        let longitude = center.longitude + east / (111_320 * cos(center.latitude * .pi / 180))
        return GeoPoint(latitude: latitude, longitude: longitude)
    }

    static func makeStore(template: DemoTemplate) -> VantageStore {
        let base = makeStore(center: template.event.location)
        guard let baseEvent = base.events.first else { return base }
        let eventID = baseEvent.id

        var event = template.event
        event.id = eventID
        event.date = baseEvent.date

        var idMap: [UUID: UUID] = [:]
        let pins = template.pins.map { pin -> VenuePin in
            var copy = pin
            copy.id = UUID()
            copy.eventId = eventID
            idMap[pin.id] = copy.id
            return copy
        }
        let gates = pins.filter { $0.kind == .gate }
        let lots = pins.filter { $0.kind == .parking }
        let baseGates = base.pins.filter { $0.kind == .gate }.map(\.id)
        let baseLots = base.pins.filter { $0.kind == .parking }.map(\.id)

        let passes = base.passes.enumerated().map { index, pass -> Pass in
            var copy = pass
            if !gates.isEmpty {
                let slot = pass.gatePinId.flatMap { baseGates.firstIndex(of: $0) } ?? index
                copy.gatePinId = gates[slot % gates.count].id
            } else {
                copy.gatePinId = nil
            }
            if !lots.isEmpty {
                let slot = pass.parkingPinId.flatMap { baseLots.firstIndex(of: $0) } ?? index
                copy.parkingPinId = lots[slot % lots.count].id
            } else {
                copy.parkingPinId = nil
            }
            if !event.sections.contains(copy.section), !event.sections.isEmpty {
                copy.section = event.sections[index % event.sections.count]
            }
            return copy
        }

        var blueprints = base.blueprints
        if var layout = template.blueprint {
            layout.eventId = eventID
            layout.updatedAt = Date()
            blueprints = [layout]
        }

        return VantageStore(events: [event], pins: pins, passes: passes, reviews: base.reviews, blueprints: blueprints)
    }

    static func makeStore(center: GeoPoint = defaultVenue) -> VantageStore {
        let eventID = UUID()

        let event = Event(
            id: eventID,
            name: "Interstellar",
            subtitle: "Cinema Under the Stars — Open Air Screening at M-Hostel",
            issuer: "THAPAR MOVIE CLUB · TMC",
            date: makeDate(2026, 12, 19, 20, 0),
            venueName: "Iconic Boys Hostel (M-Hostel)",
            address: "Iconic Boys Hostel (M-Hostel), TIET Campus, Bhadson Road, Patiala 147004",
            city: "Thapar Institute, Patiala",
            location: center,
            sections: ["Lawn Block A", "Lawn Block B", "Balcony", "VIP Lounge"],
            theme: .cosmic
        )

        let parkingOne = VenuePin(eventId: eventID, name: "Parking Lot P1 · M-Hostel", kind: .parking, point: offset(center, north: -20, east: 90), address: "M-Hostel Parking, TIET Campus")
        let parkingTwo = VenuePin(eventId: eventID, name: "Parking Lot P2 · Main Gate", kind: .parking, point: GeoPoint(latitude: 30.35310, longitude: 76.36720), address: "Main Gate Car & Bike Stand, Bhadson Road")
        let gateA = VenuePin(eventId: eventID, name: "Gate A - North", kind: .gate, point: offset(center, north: 45, east: 10), address: "M-Hostel North Entrance")
        let gateB = VenuePin(eventId: eventID, name: "Gate B - South", kind: .gate, point: offset(center, north: -45, east: -10), address: "M-Hostel South Entrance")

        let passes = [
            Pass(passId: "TMC-INTR-2609", eventId: eventID, holderName: "Gurnoor", section: "Lawn Block B", row: "7", seat: "23", ticketType: "Member Pass · Free Seating Zone", parkingPinId: parkingOne.id, gatePinId: gateA.id, theme: .cosmic, inWallet: false, createdAt: Date().addingTimeInterval(-86_400 * 3)),
            Pass(passId: "TMC-INTR-0410", eventId: eventID, holderName: "Pawan Kumar", section: "Balcony", row: "C", seat: "14", ticketType: "Premium Pass · Balcony", parkingPinId: parkingTwo.id, gatePinId: gateB.id, theme: .emerald, inWallet: false, createdAt: Date().addingTimeInterval(-86_400 * 2)),
            Pass(passId: "TMC-INTR-3110", eventId: eventID, holderName: "Mehakpreet Kaur", section: "VIP Lounge", row: "E", seat: "09", ticketType: "VIP Pass · Limited Seats", parkingPinId: parkingOne.id, gatePinId: gateB.id, theme: .crimson, inWallet: false, createdAt: Date().addingTimeInterval(-86_400))
        ]

        let reviews = [
            Review(targetId: eventID.uuidString, authorName: "Aakash Mehta", rating: 5, text: "Amazing open-air vibe — the seat locator saved me so much time finding Lawn Block B!", createdAt: Date().addingTimeInterval(-86_400 * 2), authorUid: "demo"),
            Review(targetId: eventID.uuidString, authorName: "Priya Nanda", rating: 4, text: "Great screening at M-Hostel but Gate A was a little congested right at entry around 7:45.", createdAt: Date().addingTimeInterval(-86_400 * 5), authorUid: "demo"),
            Review(targetId: "ev-jurassic", authorName: "Simran Kaur", rating: 5, text: "Nostalgic and beautifully projected. Parking near the Auditorium filled up fast though.", createdAt: Date().addingTimeInterval(-86_400 * 21), authorUid: "demo")
        ]

        let layout = BlueprintTemplates.generate(
            .lawn,
            options: TemplateOptions(blocks: 4, width: 60, depth: 60, tiers: 12, rise: 0.4, rotation: 0),
            center: BlueprintPoint(x: 0, y: 0),
            sections: event.sections
        )
        let blueprint = VenueBlueprint(eventId: eventID, origin: center, zones: layout.zones, paths: layout.paths, updatedAt: Date())

        return VantageStore(events: [event], pins: [parkingOne, parkingTwo, gateA, gateB], passes: passes, reviews: reviews, blueprints: [blueprint])
    }

    private static func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.timeZone = TimeZone(identifier: "Asia/Kolkata")
        return Calendar(identifier: .gregorian).date(from: components) ?? Date()
    }
}
