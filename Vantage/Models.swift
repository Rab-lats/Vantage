import Foundation
import CoreLocation

enum UserRole: String, Codable, CaseIterable, Identifiable {
    case attendee
    case organizer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .attendee:
            return "Attendee"
        case .organizer:
            return "Organizer"
        }
    }

    var systemImage: String {
        switch self {
        case .attendee:
            return "ticket.fill"
        case .organizer:
            return "person.badge.key.fill"
        }
    }
}

struct AppUser: Codable, Equatable {
    var uid: String
    var name: String
    var email: String
    var role: UserRole
    var isGuest: Bool

    var initial: String {
        let cleaned = name.trimmed
        return cleaned.isEmpty ? "V" : String(cleaned.prefix(1)).uppercased()
    }
}

struct GeoPoint: Codable, Hashable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var formatted: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }
}

enum PinKind: String, Codable, CaseIterable, Identifiable {
    case parking
    case gate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .parking:
            return "Parking"
        case .gate:
            return "Gate"
        }
    }

    var systemImage: String {
        switch self {
        case .parking:
            return "parkingsign"
        case .gate:
            return "door.left.hand.open"
        }
    }

    var colorHex: UInt32 {
        switch self {
        case .parking:
            return 0x4A63E8
        case .gate:
            return 0x22A34E
        }
    }
}

struct VenuePin: Identifiable, Codable, Hashable {
    var id = UUID()
    var eventId: UUID
    var name: String
    var kind: PinKind
    var point: GeoPoint
    var address: String
}

enum PassTheme: String, Codable, CaseIterable, Identifiable {
    case cosmic
    case emerald
    case crimson

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cosmic:
            return "Cosmic"
        case .emerald:
            return "Emerald"
        case .crimson:
            return "Crimson"
        }
    }
}

struct Event: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var subtitle: String
    var issuer: String
    var date: Date
    var venueName: String
    var address: String
    var city: String
    var location: GeoPoint
    var sections: [String]
    var theme: PassTheme

    var dateLine: String {
        "\(DateText.format(date, "dd MMM yyyy").uppercased()) · \(DateText.format(date, "h:mm a"))"
    }

    var shortDate: String {
        DateText.format(date, "dd MMM")
    }
}

struct Pass: Identifiable, Codable, Hashable {
    var id = UUID()
    var passId: String
    var eventId: UUID
    var holderName: String
    var section: String
    var row: String
    var seat: String
    var ticketType: String
    var parkingPinId: UUID?
    var gatePinId: UUID?
    var theme: PassTheme
    var inWallet: Bool
    var createdAt = Date()
    var ownerUid: String?
    var holderEmail: String?

    var seatLine: String {
        "\(section) · Row \(row) · Seat \(seat)"
    }
}

struct Review: Identifiable, Codable, Hashable {
    var id = UUID()
    var targetId: String
    var authorName: String
    var rating: Int
    var text: String
    var createdAt: Date
    var authorUid: String?

    var initial: String {
        let cleaned = authorName.trimmed
        return cleaned.isEmpty ? "?" : String(cleaned.prefix(1)).uppercased()
    }
}

struct PastEvent: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var subtitle: String
    var venue: String
    var date: Date
    var rating: Double
    var theme: PassTheme
}

enum PhotoCategory: String, Codable, CaseIterable, Identifiable {
    case gates
    case seats
    case parking
    case food

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gates:
            return "Gates"
        case .seats:
            return "Seats"
        case .parking:
            return "Parking"
        case .food:
            return "Food Counters"
        }
    }
}

struct CommunityPhoto: Identifiable, Codable, Hashable {
    var id = UUID()
    var eventId: UUID
    var category: PhotoCategory
    var fileName: String
    var createdAt: Date
}

enum DateText {
    static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    static func relative(_ date: Date) -> String {
        if Date().timeIntervalSince(date) < 60 {
            return "Just now"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

enum Geo {
    static func haversineMeters(_ from: CLLocationCoordinate2D, _ to: CLLocationCoordinate2D) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = from.latitude * .pi / 180
        let lat2 = to.latitude * .pi / 180
        let deltaLat = (to.latitude - from.latitude) * .pi / 180
        let deltaLon = (to.longitude - from.longitude) * .pi / 180
        let h = sin(deltaLat / 2) * sin(deltaLat / 2) + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    static func formatDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        return String(format: "%.1f km", meters / 1000)
    }

    static func walkingMinutes(_ meters: Double) -> Int {
        max(1, Int((meters / 80).rounded()))
    }

    static func drivingMinutes(_ meters: Double) -> Int {
        max(1, Int((meters / 400).rounded()))
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
