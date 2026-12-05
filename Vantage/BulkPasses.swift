import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct PassDraft {
    var holderName: String
    var holderEmail: String?
    var section: String
    var row: String
    var seat: String
    var ticketType: String
    var gatePinId: UUID?
    var parkingPinId: UUID?
    var theme: PassTheme
    var warning: String?
}

struct ImportedRow {
    var name: String
    var email: String
    var section: String
    var row: String
    var seat: String
    var ticketType: String
    var gate: String
    var parking: String
}

enum CSVParser {
    static func parse(_ text: String) -> [[String]] {
        var content = text
        if content.hasPrefix("\u{FEFF}") {
            content.removeFirst()
        }
        let firstLine = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let delimiter: Character
        if firstLine.contains("\t") {
            delimiter = "\t"
        } else if firstLine.filter({ $0 == ";" }).count > firstLine.filter({ $0 == "," }).count {
            delimiter = ";"
        } else {
            delimiter = ","
        }

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(content)
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"" {
                inQuotes = true
            } else if character == delimiter {
                row.append(field)
                field = ""
            } else if character.isNewline {
                row.append(field)
                field = ""
                if row.contains(where: { !$0.trimmed.isEmpty }) {
                    rows.append(row)
                }
                row = []
            } else {
                field.append(character)
            }
            index += 1
        }

        row.append(field)
        if row.contains(where: { !$0.trimmed.isEmpty }) {
            rows.append(row)
        }
        return rows.map { $0.map(\.trimmed) }
    }

    static func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}

enum CSVImport {
    static let template = """
    name,email,section,row,seat,ticket_type,gate,parking
    Aakash Mehta,aakash@gmail.com,Lawn Block A,A,1,General Admission,,
    Priya Nanda,priya@gmail.com,Balcony,C,14,Premium Pass,Gate B,
    Rehan Kapoor,,,,,,,
    """

    static func records(from table: [[String]]) -> (rows: [ImportedRow], error: String?) {
        guard let header = table.first else {
            return ([], "The file is empty.")
        }
        let keys = header.map {
            $0.lowercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "_", with: "")
                .replacingOccurrences(of: "-", with: "")
        }

        func column(_ names: [String]) -> Int? {
            keys.firstIndex { names.contains($0) }
        }

        guard let nameIndex = column(["name", "attendee", "attendeename", "holder", "holdername", "fullname"]) else {
            return ([], "Couldn't find a 'name' column. The first row must be the header (download the template).")
        }
        let emailIndex = column(["email", "emailaddress", "mail", "emailid"])
        let sectionIndex = column(["section", "block", "zone", "stand"])
        let rowIndex = column(["row"])
        let seatIndex = column(["seat", "seatno", "seatnumber"])
        let typeIndex = column(["tickettype", "type", "ticket", "category", "tier"])
        let gateIndex = column(["gate", "entry", "entrygate"])
        let parkingIndex = column(["parking", "lot", "parkinglot"])

        func value(_ row: [String], _ index: Int?) -> String {
            guard let index, index < row.count else { return "" }
            return row[index]
        }

        let rows = table.dropFirst().compactMap { row -> ImportedRow? in
            let name = value(row, nameIndex)
            guard !name.isEmpty else { return nil }
            return ImportedRow(
                name: name,
                email: value(row, emailIndex),
                section: value(row, sectionIndex),
                row: value(row, rowIndex),
                seat: value(row, seatIndex),
                ticketType: value(row, typeIndex),
                gate: value(row, gateIndex),
                parking: value(row, parkingIndex)
            )
        }
        return (rows, rows.isEmpty ? "No attendee rows found below the header." : nil)
    }
}

enum PassAllocator {
    static func plan(rows: [ImportedRow], event: Event, gates: [VenuePin], lots: [VenuePin], existing: [Pass], defaultTicketType: String, theme: PassTheme) -> [PassDraft] {
        let eventPasses = existing.filter { $0.eventId == event.id }
        var gateLoad: [UUID: Int] = [:]
        for gate in gates {
            gateLoad[gate.id] = eventPasses.filter { $0.gatePinId == gate.id }.count
        }
        var taken = Set(eventPasses.map { key($0.section, $0.row, $0.seat) })
        var nextSeat: [String: Int] = [:]

        return rows.map { row in
            var warnings: [String] = []

            let section: String
            if let match = event.sections.first(where: { $0.caseInsensitiveCompare(row.section) == .orderedSame }) {
                section = match
            } else {
                section = event.sections.first ?? "General"
                if !row.section.isEmpty {
                    warnings.append("Unknown section '\(row.section)' → \(section)")
                }
            }

            let rowLabel = row.row.isEmpty ? "A" : row.row.uppercased()
            var seat = row.seat
            if seat.isEmpty || taken.contains(key(section, rowLabel, seat)) {
                if !seat.isEmpty {
                    warnings.append("Seat \(seat) taken → reassigned")
                }
                let counterKey = key(section, rowLabel, "")
                var number = nextSeat[counterKey, default: 1]
                while taken.contains(key(section, rowLabel, String(number))) {
                    number += 1
                }
                seat = String(number)
                nextSeat[counterKey] = number + 1
            }
            taken.insert(key(section, rowLabel, seat))

            let gate = match(row.gate, in: gates) ?? gates.min { gateLoad[$0.id, default: 0] < gateLoad[$1.id, default: 0] }
            if let gate {
                gateLoad[gate.id, default: 0] += 1
            }
            if !row.gate.isEmpty, match(row.gate, in: gates) == nil {
                warnings.append("Gate '\(row.gate)' not found → auto")
            }

            let parking = match(row.parking, in: lots) ?? nearest(to: gate, in: lots)
            if !row.parking.isEmpty, match(row.parking, in: lots) == nil {
                warnings.append("Parking '\(row.parking)' not found → nearest")
            }

            return PassDraft(
                holderName: row.name,
                holderEmail: row.email.contains("@") ? row.email.lowercased() : nil,
                section: section,
                row: rowLabel,
                seat: seat,
                ticketType: row.ticketType.isEmpty ? defaultTicketType : row.ticketType,
                gatePinId: gate?.id,
                parkingPinId: parking?.id,
                theme: theme,
                warning: warnings.isEmpty ? nil : warnings.joined(separator: " · ")
            )
        }
    }

    static func generatedRows(count: Int, sections: [String], seatsPerRow: Int, namePrefix: String, event: Event, existing: [Pass]) -> [ImportedRow] {
        guard count > 0, !sections.isEmpty, seatsPerRow > 0 else { return [] }
        let taken = Set(existing.filter { $0.eventId == event.id }.map { key($0.section, $0.row, $0.seat) })
        var rows: [ImportedRow] = []
        var rowIndex = 0
        let prefix = namePrefix.trimmed.isEmpty ? "Attendee" : namePrefix.trimmed
        while rows.count < count, rowIndex < 200 {
            for section in sections {
                let label = rowLabel(rowIndex)
                for seatNumber in 1...seatsPerRow where rows.count < count {
                    let seat = String(seatNumber)
                    guard !taken.contains(key(section, label, seat)) else { continue }
                    rows.append(ImportedRow(
                        name: "\(prefix) \(String(format: "%03d", rows.count + 1))",
                        email: "",
                        section: section,
                        row: label,
                        seat: seat,
                        ticketType: "",
                        gate: "",
                        parking: ""
                    ))
                }
                if rows.count >= count {
                    break
                }
            }
            rowIndex += 1
        }
        return rows
    }

    static func rowLabel(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        if index < letters.count {
            return String(letters[index])
        }
        return String(letters[(index / letters.count - 1) % letters.count]) + String(letters[index % letters.count])
    }

    static func match(_ text: String, in pins: [VenuePin]) -> VenuePin? {
        let query = text.trimmed.lowercased()
        guard !query.isEmpty else { return nil }
        return pins.first { $0.name.lowercased() == query } ?? pins.first { $0.name.lowercased().contains(query) }
    }

    static func nearest(to gate: VenuePin?, in lots: [VenuePin]) -> VenuePin? {
        guard let gate else { return lots.first }
        return lots.min {
            Geo.haversineMeters($0.point.coordinate, gate.point.coordinate) < Geo.haversineMeters($1.point.coordinate, gate.point.coordinate)
        }
    }

    private static func key(_ section: String, _ row: String, _ seat: String) -> String {
        "\(section.lowercased())|\(row.lowercased())|\(seat.lowercased())"
    }
}

struct BulkPassesView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let eventID: UUID

    enum Mode: String, CaseIterable, Identifiable {
        case importFile = "Import CSV"
        case generate = "Auto-Generate"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .importFile
    @State private var showImporter = false
    @State private var importedRows: [ImportedRow] = []
    @State private var fileName = ""
    @State private var importError: String?
    @State private var count = 50
    @State private var seatsPerRow = 20
    @State private var namePrefix = "Attendee"
    @State private var ticketType = "General Admission"
    @State private var selectedSections: Set<String> = []
    @State private var theme: PassTheme = .cosmic
    @State private var isCreating = false
    @State private var templateURL: URL?

    private var event: Event? {
        appState.event(id: eventID)
    }

    private func drafts(for event: Event) -> [PassDraft] {
        let rows: [ImportedRow]
        switch mode {
        case .importFile:
            rows = importedRows
        case .generate:
            let sections = event.sections.filter { selectedSections.contains($0) }
            rows = PassAllocator.generatedRows(count: count, sections: sections, seatsPerRow: seatsPerRow, namePrefix: namePrefix, event: event, existing: appState.passes)
        }
        return PassAllocator.plan(
            rows: rows,
            event: event,
            gates: appState.pins(for: event.id, kind: .gate),
            lots: appState.pins(for: event.id, kind: .parking),
            existing: appState.passes,
            defaultTicketType: ticketType.trimmed.isEmpty ? "General Admission" : ticketType.trimmed,
            theme: theme
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if let event {
                    form(event)
                } else {
                    ContentUnavailableView("Event Not Found", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .navigationTitle("Bulk Passes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
        ) { result in
            switch result {
            case .success(let url):
                load(url)
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
        .onAppear {
            if let event {
                selectedSections = Set(event.sections)
                theme = event.theme
            }
            templateURL = Self.writeTemplate()
        }
        .toastHost()
    }

    private func form(_ event: Event) -> some View {
        let planned = drafts(for: event)
        let gates = appState.pins(for: event.id, kind: .gate)
        let lots = appState.pins(for: event.id, kind: .parking)
        let warnings = planned.filter { $0.warning != nil }.count
        let emailCount = planned.filter { $0.holderEmail != nil }.count

        return Form {
            Section {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(mode == .importFile
                     ? "Import your attendee list. Blank seat, gate or parking cells are filled in automatically."
                     : "Generate a block of numbered passes when you only know the ticket count.")
            }

            if mode == .importFile {
                Section {
                    Button {
                        showImporter = true
                    } label: {
                        Label(fileName.isEmpty ? "Choose CSV File" : "Replace File", systemImage: "doc.badge.plus")
                    }
                    if let templateURL {
                        ShareLink(item: templateURL) {
                            Label("Get Template CSV", systemImage: "arrow.down.doc")
                        }
                    }
                    if !fileName.isEmpty {
                        LabeledContent(fileName, value: "\(importedRows.count) attendees")
                    }
                    if let importError {
                        Label(importError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.system(size: 13))
                    }
                } header: {
                    Text("Spreadsheet")
                } footer: {
                    Text("From Excel: File → Save As → CSV UTF-8. From Google Sheets: File → Download → CSV. Columns: name (required), email, section, row, seat, ticket_type, gate, parking. Rows with an email appear automatically in that person's wallet when they sign in with Google.")
                }
            } else {
                Section("Passes") {
                    Stepper(value: $count, in: 1...1000, step: 10) {
                        LabeledContent("How many", value: "\(count)")
                    }
                    Stepper(value: $seatsPerRow, in: 5...80, step: 5) {
                        LabeledContent("Seats per row", value: "\(seatsPerRow)")
                    }
                    TextField("Name prefix", text: $namePrefix)
                }
                Section {
                    ForEach(event.sections, id: \.self) { section in
                        Button {
                            if selectedSections.contains(section) {
                                selectedSections.remove(section)
                            } else {
                                selectedSections.insert(section)
                            }
                        } label: {
                            HStack {
                                Text(section)
                                    .foregroundStyle(VColor.text)
                                Spacer()
                                if selectedSections.contains(section) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(VColor.accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Sections to fill")
                } footer: {
                    Text("Seats fill section by section, row A first, skipping seats that already have a pass.")
                }
            }

            Section("Defaults") {
                TextField("Ticket type", text: $ticketType)
                Picker("Theme", selection: $theme) {
                    ForEach(PassTheme.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                if planned.isEmpty {
                    Text(mode == .importFile ? "Choose a CSV file to preview passes." : "Pick at least one section.")
                        .foregroundStyle(VColor.gray)
                } else {
                    ForEach(Array(planned.prefix(6).enumerated()), id: \.offset) { _, draft in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(draft.holderName)
                                    .font(.system(size: 14.5, weight: .semibold))
                                if draft.holderEmail != nil {
                                    Image(systemName: "envelope.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(VColor.accent)
                                }
                            }
                            Text("\(draft.section) · Row \(draft.row) · Seat \(draft.seat)")
                                .font(.system(size: 12.5))
                                .foregroundStyle(VColor.gray)
                            Text("\(appState.pin(id: draft.gatePinId)?.name ?? "No gate") → \(appState.pin(id: draft.parkingPinId)?.name ?? "No parking")")
                                .font(.system(size: 12))
                                .foregroundStyle(VColor.accent)
                            if let warning = draft.warning {
                                Text(warning)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(VColor.warn)
                            }
                        }
                    }
                    if planned.count > 6 {
                        Text("+ \(planned.count - 6) more")
                            .foregroundStyle(VColor.gray)
                    }
                }
            } header: {
                Text("Preview · \(planned.count) passes")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if !gates.isEmpty {
                        Text("Gate balance: " + gates.map { gate in
                            "\(gate.name) +\(planned.filter { $0.gatePinId == gate.id }.count)"
                        }.joined(separator: " · "))
                    }
                    if gates.isEmpty || lots.isEmpty {
                        Text("Drop Gate and Parking pins first so passes get gate-aware assignments.")
                            .foregroundStyle(VColor.warn)
                    }
                    if emailCount > 0 {
                        Text("\(emailCount) passes are linked to an email and will auto-appear on Google sign-in.")
                    }
                    if warnings > 0 {
                        Text("\(warnings) rows were adjusted (see orange notes).")
                            .foregroundStyle(VColor.warn)
                    }
                }
            }

            Section {
                Button {
                    create(planned, eventID: event.id)
                } label: {
                    HStack {
                        Spacer()
                        if isCreating {
                            ProgressView()
                        } else {
                            Label("Create \(planned.count) Passes", systemImage: "qrcode")
                                .font(.system(size: 15.5, weight: .semibold))
                        }
                        Spacer()
                    }
                }
                .disabled(planned.isEmpty || isCreating)
            }
        }
    }

    private func create(_ planned: [PassDraft], eventID: UUID) {
        isCreating = true
        Task {
            let created = await appState.createPasses(eventID: eventID, drafts: planned)
            isCreating = false
            if created > 0 {
                dismiss()
            }
        }
    }

    private func load(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            importError = "Couldn't read that file. Save it as CSV and try again."
            return
        }
        let result = CSVImport.records(from: CSVParser.parse(text))
        importedRows = result.rows
        importError = result.error
        fileName = url.lastPathComponent
    }

    private static func writeTemplate() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Vantage-Attendees-Template.csv")
        do {
            try CSVImport.template.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

struct PassExportView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let eventID: UUID

    @State private var csvURL: URL?
    @State private var pdfURL: URL?
    @State private var isBuilding = true

    var body: some View {
        let passes = appState.passes(for: eventID).sorted { ($0.section, $0.row, $0.seat) < ($1.section, $1.row, $1.seat) }
        let scanned = passes.filter(\.inWallet).count

        NavigationStack {
            Form {
                Section {
                    LabeledContent("Passes", value: "\(passes.count)")
                    LabeledContent("Claimed by attendees", value: "\(scanned)")
                    LabeledContent("Email-linked", value: "\(passes.filter { $0.holderEmail != nil }.count)")
                }

                Section {
                    if isBuilding {
                        HStack {
                            ProgressView()
                            Text("Preparing files…")
                                .foregroundStyle(VColor.gray)
                        }
                    }
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label("QR Codes PDF (print or email)", systemImage: "doc.richtext")
                        }
                    }
                    if let csvURL {
                        ShareLink(item: csvURL) {
                            Label("Pass List CSV (open in Excel)", systemImage: "tablecells")
                        }
                    }
                } header: {
                    Text("Export")
                } footer: {
                    Text("The PDF has six QR cards per A4 page. Print and hand them out, or mail-merge the CSV pass IDs.")
                }
            }
            .navigationTitle("Export Passes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .task {
            let event = appState.event(id: eventID)
            csvURL = PassExporter.csv(passes: passes, event: event, appState: appState)
            pdfURL = PassExporter.pdf(passes: passes, event: event, appState: appState)
            isBuilding = false
        }
    }
}

@MainActor
enum PassExporter {
    static func baseName(_ event: Event?) -> String {
        let raw = event?.name ?? "Event"
        let cleaned = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        return "Vantage-\(cleaned.isEmpty ? "Event" : cleaned)-Passes"
    }

    static func csv(passes: [Pass], event: Event?, appState: AppState) -> URL? {
        var lines = ["pass_id,name,email,section,row,seat,ticket_type,gate,parking,status"]
        for pass in passes {
            let fields = [
                pass.passId,
                pass.holderName,
                pass.holderEmail ?? "",
                pass.section,
                pass.row,
                pass.seat,
                pass.ticketType,
                appState.pin(id: pass.gatePinId)?.name ?? "",
                appState.pin(id: pass.parkingPinId)?.name ?? "",
                pass.inWallet ? "claimed" : "issued"
            ]
            lines.append(fields.map(CSVParser.escape).joined(separator: ","))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(baseName(event)).csv")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    static func pdf(passes: [Pass], event: Event?, appState: AppState) -> URL? {
        guard !passes.isEmpty else { return nil }
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let columns = 2
        let rowsPerPage = 3
        let perPage = columns * rowsPerPage
        let marginX: CGFloat = 30
        let top: CGFloat = 64
        let cellWidth = (page.width - marginX * 2) / CGFloat(columns)
        let cellHeight = (page.height - top - 30) / CGFloat(rowsPerPage)
        let totalPages = Int((Double(passes.count) / Double(perPage)).rounded(.up))

        let data = renderer.pdfData { context in
            for (index, pass) in passes.enumerated() {
                if index % perPage == 0 {
                    context.beginPage()
                    context.cgContext.interpolationQuality = .none
                    let pageNumber = index / perPage + 1
                    draw("\(event?.name ?? "Event") · Vantage Passes", in: CGRect(x: marginX, y: 24, width: page.width - marginX * 2, height: 20), font: .systemFont(ofSize: 14, weight: .bold), color: .black, alignment: .left)
                    draw("Page \(pageNumber) of \(totalPages)", in: CGRect(x: marginX, y: 24, width: page.width - marginX * 2, height: 20), font: .systemFont(ofSize: 10), color: .gray, alignment: .right)
                }
                let slot = index % perPage
                let column = slot % columns
                let row = slot / columns
                let card = CGRect(
                    x: marginX + CGFloat(column) * cellWidth + 6,
                    y: top + CGFloat(row) * cellHeight + 6,
                    width: cellWidth - 12,
                    height: cellHeight - 12
                )
                UIColor(white: 0.8, alpha: 1).setStroke()
                let border = UIBezierPath(roundedRect: card, cornerRadius: 12)
                border.setLineDash([4, 3], count: 2, phase: 0)
                border.lineWidth = 1
                border.stroke()

                if let qr = QRCodeGenerator.image(for: pass.passId, scale: 8) {
                    qr.draw(in: CGRect(x: card.midX - 65, y: card.minY + 12, width: 130, height: 130))
                }
                var y = card.minY + 150
                draw(pass.passId, in: CGRect(x: card.minX + 8, y: y, width: card.width - 16, height: 16), font: .monospacedSystemFont(ofSize: 12, weight: .bold), color: .black, alignment: .center)
                y += 18
                draw(pass.holderName, in: CGRect(x: card.minX + 8, y: y, width: card.width - 16, height: 16), font: .systemFont(ofSize: 12, weight: .semibold), color: .darkGray, alignment: .center)
                y += 17
                draw(pass.seatLine, in: CGRect(x: card.minX + 8, y: y, width: card.width - 16, height: 15), font: .systemFont(ofSize: 10.5), color: .gray, alignment: .center)
                y += 15
                let gate = appState.pin(id: pass.gatePinId)?.name ?? "Gate TBA"
                let parking = appState.pin(id: pass.parkingPinId)?.name ?? "Parking TBA"
                draw("\(gate) · \(parking)", in: CGRect(x: card.minX + 8, y: y, width: card.width - 16, height: 15), font: .systemFont(ofSize: 9.5), color: .gray, alignment: .center)
            }
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(baseName(event)).pdf")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    private static func draw(_ text: String, in rect: CGRect, font: UIFont, color: UIColor, alignment: NSTextAlignment) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
