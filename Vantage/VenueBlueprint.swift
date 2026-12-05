import Foundation
import CoreLocation

struct BlueprintPoint: Codable, Hashable {
    var x: Double
    var y: Double

    func distance(to other: BlueprintPoint) -> Double {
        hypot(x - other.x, y - other.y)
    }

    func rotated(by radians: Double) -> BlueprintPoint {
        BlueprintPoint(x: x * cos(radians) - y * sin(radians), y: x * sin(radians) + y * cos(radians))
    }

    static func + (lhs: BlueprintPoint, rhs: BlueprintPoint) -> BlueprintPoint {
        BlueprintPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    static func - (lhs: BlueprintPoint, rhs: BlueprintPoint) -> BlueprintPoint {
        BlueprintPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    static func * (lhs: BlueprintPoint, rhs: Double) -> BlueprintPoint {
        BlueprintPoint(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    var length: Double {
        hypot(x, y)
    }

    var normalized: BlueprintPoint {
        let value = length
        return value > 0 ? BlueprintPoint(x: x / value, y: y / value) : BlueprintPoint(x: 0, y: 1)
    }
}

extension Array where Element == BlueprintPoint {
    var centroid: BlueprintPoint {
        guard !isEmpty else { return BlueprintPoint(x: 0, y: 0) }
        let sum = reduce(BlueprintPoint(x: 0, y: 0), +)
        return sum * (1 / Double(count))
    }

    var candidatePoints: [BlueprintPoint] {
        guard count > 1 else { return self }
        var result = self
        for index in indices {
            let next = self[(index + 1) % count]
            result.append((self[index] + next) * 0.5)
        }
        return result
    }

    func contains(_ point: BlueprintPoint) -> Bool {
        guard count > 2 else { return false }
        var inside = false
        var previous = self[count - 1]
        for current in self {
            if (current.y > point.y) != (previous.y > point.y) {
                let crossing = (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x
                if point.x < crossing {
                    inside.toggle()
                }
            }
            previous = current
        }
        return inside
    }
}

enum ZoneKind: String, Codable, CaseIterable, Identifiable {
    case block
    case stage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .block:
            return "Seating Block"
        case .stage:
            return "Stage / Field"
        }
    }
}

struct BlueprintZone: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var kind: ZoneKind
    var polygon: [BlueprintPoint]
    var sectionName: String?
    var tiers: Int
    var rise: Double
}

struct BlueprintPath: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var points: [BlueprintPoint]
    var isClosed: Bool
}

struct VenueBlueprint: Codable, Hashable {
    var eventId: UUID
    var origin: GeoPoint
    var zones: [BlueprintZone]
    var paths: [BlueprintPath]
    var updatedAt: Date

    var stageCenter: BlueprintPoint {
        zones.first { $0.kind == .stage }?.polygon.centroid ?? BlueprintPoint(x: 0, y: 0)
    }
}

struct LocalProjection {
    let origin: CLLocationCoordinate2D

    private var metersPerDegreeLatitude: Double {
        110_574
    }

    private var metersPerDegreeLongitude: Double {
        111_320 * cos(origin.latitude * .pi / 180)
    }

    func point(_ coordinate: CLLocationCoordinate2D) -> BlueprintPoint {
        BlueprintPoint(
            x: (coordinate.longitude - origin.longitude) * metersPerDegreeLongitude,
            y: (coordinate.latitude - origin.latitude) * metersPerDegreeLatitude
        )
    }

    func coordinate(_ point: BlueprintPoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: origin.latitude + point.y / metersPerDegreeLatitude,
            longitude: origin.longitude + point.x / metersPerDegreeLongitude
        )
    }
}

enum VenueTemplate: String, CaseIterable, Identifiable {
    case stadium = "Stadium Bowl"
    case hall = "Auditorium / Hall"
    case lawn = "Open-Air Lawn"

    var id: String { rawValue }

    var defaults: TemplateOptions {
        switch self {
        case .stadium:
            return TemplateOptions(blocks: 12, width: 100, depth: 18, tiers: 20, rise: 10, rotation: 0)
        case .hall:
            return TemplateOptions(blocks: 6, width: 30, depth: 40, tiers: 15, rise: 5, rotation: 0)
        case .lawn:
            return TemplateOptions(blocks: 4, width: 60, depth: 60, tiers: 12, rise: 0.4, rotation: 0)
        }
    }

    var widthLabel: String {
        self == .stadium ? "Field length" : "Venue width"
    }

    var depthLabel: String {
        self == .stadium ? "Stand depth" : "Venue depth"
    }
}

struct TemplateOptions {
    var blocks: Int
    var width: Double
    var depth: Double
    var tiers: Int
    var rise: Double
    var rotation: Double
}

enum BlueprintTemplates {
    static func generate(_ template: VenueTemplate, options: TemplateOptions, center: BlueprintPoint, sections: [String]) -> (zones: [BlueprintZone], paths: [BlueprintPath]) {
        let raw: (zones: [BlueprintZone], paths: [BlueprintPath])
        switch template {
        case .stadium:
            raw = stadium(options, sections: sections)
        case .hall:
            raw = hall(options, sections: sections, stageName: "Stage")
        case .lawn:
            raw = hall(options, sections: sections, stageName: "Screen / Stage")
        }
        let radians = options.rotation * .pi / 180
        func transform(_ point: BlueprintPoint) -> BlueprintPoint {
            point.rotated(by: radians) + center
        }
        let zones = raw.zones.map { zone -> BlueprintZone in
            var copy = zone
            copy.polygon = zone.polygon.map(transform)
            return copy
        }
        let paths = raw.paths.map { path -> BlueprintPath in
            var copy = path
            copy.points = path.points.map(transform)
            return copy
        }
        return (zones, paths)
    }

    private static func blockName(_ index: Int, sections: [String]) -> (name: String, section: String?) {
        if index < sections.count {
            return (sections[index], sections[index])
        }
        return ("Block \(index + 1)", nil)
    }

    private static func stadium(_ options: TemplateOptions, sections: [String]) -> (zones: [BlueprintZone], paths: [BlueprintPath]) {
        let radiusX = options.width / 2
        let radiusY = options.width / 2 * 0.65
        let gap = 2.0
        let count = max(2, options.blocks)

        func ellipse(_ angle: Double, offset: Double) -> BlueprintPoint {
            BlueprintPoint(x: (radiusX + offset) * cos(angle), y: (radiusY + offset) * sin(angle))
        }

        var zones: [BlueprintZone] = []
        let field = (0..<32).map { index in
            ellipse(Double(index) / 32 * 2 * .pi, offset: 0)
        }
        zones.append(BlueprintZone(name: "Field", kind: .stage, polygon: field, sectionName: nil, tiers: 0, rise: 0.3))

        let slice = 2 * Double.pi / Double(count)
        let gapAngle = 0.025
        for index in 0..<count {
            let start = Double(index) * slice + gapAngle
            let end = Double(index + 1) * slice - gapAngle
            let steps = 4
            let inner = (0...steps).map { step in
                ellipse(start + (end - start) * Double(step) / Double(steps), offset: gap)
            }
            let outer = (0...steps).reversed().map { step in
                ellipse(start + (end - start) * Double(step) / Double(steps), offset: gap + options.depth)
            }
            let naming = blockName(index, sections: sections)
            zones.append(BlueprintZone(name: naming.name, kind: .block, polygon: inner + outer, sectionName: naming.section, tiers: options.tiers, rise: options.rise))
        }

        let concourse = (0..<48).map { index in
            ellipse(Double(index) / 48 * 2 * .pi, offset: gap + options.depth + 4)
        }
        let paths = [BlueprintPath(name: "Outer Concourse", points: concourse, isClosed: true)]
        return (zones, paths)
    }

    private static func hall(_ options: TemplateOptions, sections: [String], stageName: String) -> (zones: [BlueprintZone], paths: [BlueprintPath]) {
        let width = options.width
        let depth = options.depth
        let aisle = 2.0
        let count = max(1, options.blocks)
        let columns = min(count, count <= 4 ? 2 : 3)
        let rowsOfBlocks = Int((Double(count) / Double(columns)).rounded(.up))

        let front = depth / 2
        let stageDepth = max(4, depth * 0.14)
        var zones: [BlueprintZone] = []
        let stage = [
            BlueprintPoint(x: -width * 0.35, y: front),
            BlueprintPoint(x: width * 0.35, y: front),
            BlueprintPoint(x: width * 0.35, y: front - stageDepth),
            BlueprintPoint(x: -width * 0.35, y: front - stageDepth)
        ]
        zones.append(BlueprintZone(name: stageName, kind: .stage, polygon: stage, sectionName: nil, tiers: 0, rise: 1.2))

        let seatingFront = front - stageDepth - 3
        let seatingBack = -depth / 2 + 3
        let blockWidth = (width - Double(columns + 1) * aisle) / Double(columns)
        let blockDepth = (seatingFront - seatingBack - Double(rowsOfBlocks - 1) * aisle) / Double(rowsOfBlocks)

        let aisleXs = (0...columns).map { column in
            -width / 2 + aisle / 2 + Double(column) * (blockWidth + aisle)
        }
        var crossYs: [Double] = [seatingFront + aisle / 2]
        for row in 1..<max(rowsOfBlocks, 1) {
            crossYs.append(seatingFront - Double(row) * (blockDepth + aisle) + aisle / 2)
        }
        crossYs.append(seatingBack - aisle / 2)

        var index = 0
        for row in 0..<rowsOfBlocks {
            for column in 0..<columns where index < count {
                let left = -width / 2 + aisle + Double(column) * (blockWidth + aisle)
                let top = seatingFront - Double(row) * (blockDepth + aisle)
                let polygon = [
                    BlueprintPoint(x: left, y: top),
                    BlueprintPoint(x: left + blockWidth, y: top),
                    BlueprintPoint(x: left + blockWidth, y: top - blockDepth),
                    BlueprintPoint(x: left, y: top - blockDepth)
                ]
                let naming = blockName(index, sections: sections)
                let rowShare = Double(row + 1) / Double(rowsOfBlocks)
                zones.append(BlueprintZone(
                    name: naming.name,
                    kind: .block,
                    polygon: polygon,
                    sectionName: naming.section,
                    tiers: options.tiers,
                    rise: options.rise * rowShare
                ))
                index += 1
            }
        }

        var paths: [BlueprintPath] = []
        for (position, x) in aisleXs.enumerated() {
            paths.append(BlueprintPath(
                name: position == 0 || position == aisleXs.count - 1 ? "Side Aisle" : "Centre Aisle",
                points: crossYs.map { BlueprintPoint(x: x, y: $0) },
                isClosed: false
            ))
        }
        for (position, y) in crossYs.enumerated() {
            paths.append(BlueprintPath(
                name: position == 0 ? "Front Walkway" : (position == crossYs.count - 1 ? "Back Walkway" : "Cross Aisle"),
                points: aisleXs.map { BlueprintPoint(x: $0, y: y) },
                isClosed: false
            ))
        }
        return (zones, paths)
    }
}

struct VenueRoute {
    var points: [BlueprintPoint]
    var entry: BlueprintPoint
    var seat: BlueprintPoint
    var seatHeight: Double
    var walkMeters: Double
    var steps: [String]
}

enum VenueRouter {
    static func targetZone(for pass: Pass, in blueprint: VenueBlueprint) -> BlueprintZone? {
        let blocks = blueprint.zones.filter { $0.kind == .block }
        return blocks.first { ($0.sectionName ?? "").caseInsensitiveCompare(pass.section) == .orderedSame }
            ?? blocks.first { $0.name.caseInsensitiveCompare(pass.section) == .orderedSame }
    }

    static func rowIndex(_ row: String) -> Int {
        let cleaned = row.trimmed.uppercased()
        if let number = Int(cleaned) {
            return max(1, number)
        }
        var value = 0
        for character in cleaned where character.isLetter && character.isASCII {
            value = value * 26 + Int(character.asciiValue ?? 65) - 64
        }
        return max(1, value)
    }

    static func frontBack(of zone: BlueprintZone, stage: BlueprintPoint) -> (front: BlueprintPoint, back: BlueprintPoint) {
        let candidates = zone.polygon.candidatePoints
        let front = candidates.min { $0.distance(to: stage) < $1.distance(to: stage) } ?? zone.polygon.centroid
        let back = candidates.max { $0.distance(to: stage) < $1.distance(to: stage) } ?? zone.polygon.centroid
        return (front, back)
    }

    static func seatPosition(for pass: Pass, in zone: BlueprintZone, blueprint: VenueBlueprint) -> (point: BlueprintPoint, height: Double) {
        let ends = frontBack(of: zone, stage: blueprint.stageCenter)
        let tiers = max(1, zone.tiers)
        let share = min(0.92, max(0.08, (Double(min(rowIndex(pass.row), tiers)) - 0.5) / Double(tiers)))
        let base = ends.front + (ends.back - ends.front) * share
        let axis = (ends.back - ends.front).normalized
        let perpendicular = BlueprintPoint(x: -axis.y, y: axis.x)
        let projections = zone.polygon.map { ($0.x - base.x) * perpendicular.x + ($0.y - base.y) * perpendicular.y }
        let low = projections.min() ?? -2
        let high = projections.max() ?? 2
        let seatNumber = Double(Int(pass.seat.filter(\.isNumber)) ?? 1)
        let seatShare = min(0.9, max(0.1, seatNumber / 30))
        let lateral = low + (high - low) * seatShare
        return (base + perpendicular * lateral, zone.rise * share)
    }

    static func route(from start: BlueprintPoint, startName: String, to zone: BlueprintZone, pass: Pass, blueprint: VenueBlueprint) -> VenueRoute {
        var nodes: [BlueprintPoint] = []
        var adjacency: [Int: [(Int, Double)]] = [:]

        func nodeIndex(_ point: BlueprintPoint) -> Int {
            if let existing = nodes.firstIndex(where: { $0.distance(to: point) < 3 }) {
                return existing
            }
            nodes.append(point)
            return nodes.count - 1
        }

        func connect(_ a: Int, _ b: Int) {
            guard a != b else { return }
            let cost = nodes[a].distance(to: nodes[b])
            adjacency[a, default: []].append((b, cost))
            adjacency[b, default: []].append((a, cost))
        }

        var segments: [(Int, Int)] = []
        for path in blueprint.paths where path.points.count > 1 {
            let indices = path.points.map(nodeIndex)
            for position in 0..<(indices.count - 1) {
                connect(indices[position], indices[position + 1])
                segments.append((indices[position], indices[position + 1]))
            }
            if path.isClosed, let first = indices.first, let last = indices.last {
                connect(last, first)
                segments.append((last, first))
            }
        }

        for node in nodes.indices {
            for (a, b) in segments where a != node && b != node {
                if distance(from: nodes[node], toSegment: nodes[a], nodes[b]) < 3 {
                    connect(node, a)
                    connect(node, b)
                }
            }
        }

        let entry = zone.polygon.candidatePoints.min { candidate, other in
            let first = nodes.map { $0.distance(to: candidate) }.min() ?? candidate.distance(to: start)
            let second = nodes.map { $0.distance(to: other) }.min() ?? other.distance(to: start)
            return first < second
        } ?? zone.polygon.centroid

        var routePoints: [BlueprintPoint] = [start]
        if !nodes.isEmpty,
           let startNode = nodes.indices.min(by: { nodes[$0].distance(to: start) < nodes[$1].distance(to: start) }),
           let endNode = nodes.indices.min(by: { nodes[$0].distance(to: entry) < nodes[$1].distance(to: entry) }) {
            let chain = shortestPath(from: startNode, to: endNode, count: nodes.count, adjacency: adjacency)
            routePoints.append(contentsOf: (chain.isEmpty ? [startNode, endNode] : chain).map { nodes[$0] })
        }
        routePoints.append(entry)

        let seat = seatPosition(for: pass, in: zone, blueprint: blueprint)
        var cleaned: [BlueprintPoint] = []
        for point in routePoints where cleaned.last.map({ $0.distance(to: point) > 0.5 }) ?? true {
            cleaned.append(point)
        }

        let walk = zip(cleaned, cleaned.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        let climbDistance = entry.distance(to: seat.point)
        let pathNames = Array(Set(blueprint.paths.map(\.name))).sorted()
        var steps = ["Enter through \(startName)."]
        if walk > 1 {
            let via = pathNames.isEmpty ? "" : " via the \(pathNames.prefix(2).joined(separator: " and ").lowercased())"
            steps.append("Walk about \(Int(walk.rounded())) m\(via) to the \(zone.name) entrance.")
        }
        if seat.height > 1 {
            steps.append("Climb to Row \(pass.row) — about \(String(format: "%.1f", seat.height)) m up, \(Int(climbDistance.rounded())) m in.")
        } else {
            steps.append("Walk \(Int(climbDistance.rounded())) m in to Row \(pass.row).")
        }
        steps.append("Seat \(pass.seat) is highlighted in yellow. Enjoy the show!")

        return VenueRoute(points: cleaned, entry: entry, seat: seat.point, seatHeight: seat.height, walkMeters: walk + climbDistance, steps: steps)
    }

    private static func distance(from point: BlueprintPoint, toSegment a: BlueprintPoint, _ b: BlueprintPoint) -> Double {
        let ab = b - a
        let lengthSquared = ab.x * ab.x + ab.y * ab.y
        guard lengthSquared > 0 else { return point.distance(to: a) }
        let t = max(0, min(1, ((point.x - a.x) * ab.x + (point.y - a.y) * ab.y) / lengthSquared))
        return point.distance(to: a + ab * t)
    }

    private static func shortestPath(from start: Int, to end: Int, count: Int, adjacency: [Int: [(Int, Double)]]) -> [Int] {
        var distances = Array(repeating: Double.infinity, count: count)
        var previous = Array(repeating: -1, count: count)
        var visited = Array(repeating: false, count: count)
        distances[start] = 0
        for _ in 0..<count {
            var current = -1
            var best = Double.infinity
            for index in 0..<count where !visited[index] && distances[index] < best {
                best = distances[index]
                current = index
            }
            guard current >= 0 else { break }
            if current == end {
                break
            }
            visited[current] = true
            for (neighbor, cost) in adjacency[current] ?? [] where distances[current] + cost < distances[neighbor] {
                distances[neighbor] = distances[current] + cost
                previous[neighbor] = current
            }
        }
        guard distances[end].isFinite else { return [] }
        var chain: [Int] = []
        var cursor = end
        while cursor >= 0 {
            chain.insert(cursor, at: 0)
            cursor = previous[cursor]
        }
        return chain
    }
}
