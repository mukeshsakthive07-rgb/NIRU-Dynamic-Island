import AppKit
import Combine
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Book Section & Theme Models
enum BookSectionCategory: String, Codable, CaseIterable, Identifiable {
    case frontMatter = "Front Matter"
    case body = "Chapters"
    case backMatter = "Back Matter"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .frontMatter: return "doc.text"
        case .body: return "book.pages"
        case .backMatter: return "person.text.rectangle"
        }
    }
}

enum ExportTargetVisibility: String, Codable, CaseIterable {
    case all = "All"
    case ebookOnly = "eBook Only"
    case printOnly = "Print Only"
}

struct BookChapter: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var subtitle: String = ""
    var category: BookSectionCategory
    var content: String
    var visibility: ExportTargetVisibility = .all

    var wordCount: Int {
        content.split { $0.isWhitespace || $0.isNewline }.count
    }
}

enum BookThemePreset: String, Codable, CaseIterable, Identifiable {
    case classicSerif = "Classic Serif"
    case modernNonFiction = "Modern Clean"
    case darkStudio = "OLED Studio"

    var id: String { rawValue }

    var fontDesign: Font.Design {
        switch self {
        case .classicSerif: return .serif
        case .modernNonFiction: return .default
        case .darkStudio: return .rounded
        }
    }

    var nsFontName: String {
        switch self {
        case .classicSerif: return "Georgia"
        case .modernNonFiction: return "Helvetica Neue"
        case .darkStudio: return "Avenir Next"
        }
    }
}

enum PreviewDeviceMode: String, CaseIterable, Identifiable {
    case print6x9 = "Print 6×9"
    case kindle = "Kindle"
    case tablet = "iPad"

    var id: String { rawValue }

    var canvasSize: CGSize {
        switch self {
        case .print6x9: return CGSize(width: 340, height: 510)
        case .kindle: return CGSize(width: 300, height: 440)
        case .tablet: return CGSize(width: 380, height: 500)
        }
    }
}

struct BookProject: Codable {
    var title: String
    var author: String
    var theme: BookThemePreset
    var sceneBreakSymbol: String
    var useDropCaps: Bool
    var indentParagraphs: Bool
    var targetWordCount: Int
    var chapters: [BookChapter]
}

// MARK: - Persistent Writing Studio & Sprint Manager
@MainActor
final class WritingStudioManager: ObservableObject {
    static let shared = WritingStudioManager()

    @Published var project: BookProject {
        didSet {
            saveProject()
            recalculateWordCounts()
        }
    }
    @Published var selectedChapterID: UUID?
    @Published var previewDevice: PreviewDeviceMode = .print6x9
    @Published var smartQuotesEnabled: Bool = true
    @Published var searchQuery: String = ""
    @Published var replaceQuery: String = ""

    @Published var dailyWordGoal: Int {
        didSet { UserDefaults.standard.set(dailyWordGoal, forKey: "niru_writing_daily_goal") }
    }
    @Published var sessionStartWords: Int = 0
    @Published var totalWords: Int = 0
    @Published var sprintSecondsRemaining: Int = 0
    @Published var isSprintRunning: Bool = false

    var onGoalOrSprintAlert: ((NotchAlert) -> Void)?

    private var didAlertGoalToday = false
    nonisolated(unsafe) private var sprintTimer: Timer?
    private let saveURL: URL

    var wordsWrittenToday: Int {
        max(0, totalWords - sessionStartWords)
    }

    var dailyProgressFraction: Double {
        guard dailyWordGoal > 0 else { return 0 }
        return min(max(Double(wordsWrittenToday) / Double(dailyWordGoal), 0), 1.0)
    }

    var sprintFormatted: String {
        let mins = sprintSecondsRemaining / 60
        let secs = sprintSecondsRemaining % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let folder = appSupport.appendingPathComponent("NIRUStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        saveURL = folder.appendingPathComponent("current_book.json")

        let savedGoal = UserDefaults.standard.integer(forKey: "niru_writing_daily_goal")
        dailyWordGoal = savedGoal > 0 ? savedGoal : 1000

        if let data = try? Data(contentsOf: saveURL),
           let decoded = try? JSONDecoder().decode(BookProject.self, from: data) {
            project = decoded
        } else {
            project = Self.defaultStarterProject()
        }

        selectedChapterID = project.chapters.first(where: { $0.category == .body })?.id ?? project.chapters.first?.id
        let initialCount = project.chapters.reduce(0) { $0 + $1.wordCount }
        totalWords = initialCount
        sessionStartWords = initialCount
    }

    deinit {
        sprintTimer?.invalidate()
    }

    private static func defaultStarterProject() -> BookProject {
        BookProject(
            title: "Untitled Manuscript",
            author: "Mukesh Sakthivel",
            theme: .classicSerif,
            sceneBreakSymbol: "* * *",
            useDropCaps: true,
            indentParagraphs: true,
            targetWordCount: 50000,
            chapters: [
                BookChapter(
                    title: "Title Page",
                    subtitle: "First Edition",
                    category: .frontMatter,
                    content: "Written and formatted in NIRU Book Studio."
                ),
                BookChapter(
                    title: "Chapter 1: The Beginning",
                    subtitle: "Part I",
                    category: .body,
                    content: "Every great system starts with a single clean line of thought.\n\n***\n\nType *** on its own line to automatically render a custom ornamental scene break in the live preview."
                ),
                BookChapter(
                    title: "About the Author",
                    category: .backMatter,
                    content: "Author bio and project notes."
                )
            ]
        )
    }

    func recalculateWordCounts() {
        let count = project.chapters.reduce(0) { $0 + $1.wordCount }
        totalWords = count
        if wordsWrittenToday >= dailyWordGoal && !didAlertGoalToday {
            didAlertGoalToday = true
            onGoalOrSprintAlert?(
                NotchAlert(
                    leftIcon: "pencil.and.outline",
                    leftColor: .orange,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: "Daily Writing Goal Hit!",
                    subtitle: "\(wordsWrittenToday) / \(dailyWordGoal) words written",
                    rightText: "\(wordsWrittenToday)w",
                    progress: 1.0
                )
            )
        }
    }

    func startSprint(minutes: Int = 15) {
        sprintTimer?.invalidate()
        sprintSecondsRemaining = minutes * 60
        isSprintRunning = true

        sprintTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isSprintRunning else { return }
                if self.sprintSecondsRemaining > 0 {
                    self.sprintSecondsRemaining -= 1
                } else {
                    self.stopSprint()
                    self.onGoalOrSprintAlert?(
                        NotchAlert(
                            leftIcon: "flame.fill",
                            leftColor: .orange,
                            rightIcon: "checkmark.circle.fill",
                            rightColor: .green,
                            title: "Writing Sprint Complete!",
                            subtitle: "Total: \(self.wordsWrittenToday) words today",
                            rightText: "\(self.wordsWrittenToday)w"
                        )
                    )
                }
            }
        }
    }

    func stopSprint() {
        sprintTimer?.invalidate()
        sprintTimer = nil
        isSprintRunning = false
    }

    func addChapter(category: BookSectionCategory) {
        let count = project.chapters.filter { $0.category == category }.count + 1
        let title = category == .body ? "Chapter \(count)" : "\(category.rawValue) \(count)"
        let chapter = BookChapter(title: title, category: category, content: "")
        project.chapters.append(chapter)
        selectedChapterID = chapter.id
    }

    func deleteChapter(_ id: UUID) {
        project.chapters.removeAll { $0.id == id }
        if selectedChapterID == id {
            selectedChapterID = project.chapters.first?.id
        }
    }

    func applySmartQuotes(to text: String) -> String {
        guard smartQuotesEnabled else { return text }
        let replaced = text.replacingOccurrences(of: "---", with: "—")
            .replacingOccurrences(of: "--", with: "–")
            .replacingOccurrences(of: "...", with: "…")

        var output = ""
        var prevChar: Character = " "
        for ch in replaced {
            if ch == "\"" {
                output.append(prevChar.isWhitespace || prevChar == "(" || prevChar == "\n" ? "“" : "”")
            } else if ch == "'" {
                output.append(prevChar.isWhitespace || prevChar == "(" || prevChar == "\n" ? "‘" : "’")
            } else {
                output.append(ch)
            }
            prevChar = ch
        }
        return output
    }

    func replaceAllInCurrentChapter() {
        guard !searchQuery.isEmpty,
              let idx = project.chapters.firstIndex(where: { $0.id == selectedChapterID }) else { return }
        project.chapters[idx].content = project.chapters[idx].content
            .replacingOccurrences(of: searchQuery, with: replaceQuery)
    }

    func importDocument() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "docx") ?? .data,
            .plainText,
            UTType(filenameExtension: "md") ?? .plainText
        ]
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        if url.pathExtension.lowercased() == "docx" {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
            process.arguments = ["-convert", "txt", "-stdout", url.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            if (try? process.run()) != nil {
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let rawText = String(data: data, encoding: .utf8) {
                    splitImportedManuscript(rawText, defaultTitle: url.deletingPathExtension().lastPathComponent)
                }
            }
        } else if let rawText = try? String(contentsOf: url, encoding: .utf8) {
            splitImportedManuscript(rawText, defaultTitle: url.deletingPathExtension().lastPathComponent)
        }
    }

    private func splitImportedManuscript(_ raw: String, defaultTitle: String) {
        let lines = raw.components(separatedBy: .newlines)
        var parsedChapters: [BookChapter] = []
        var currentTitle = defaultTitle
        var currentLines: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("chapter ") || trimmed.hasPrefix("# ") {
                if !currentLines.isEmpty {
                    parsedChapters.append(BookChapter(
                        title: currentTitle,
                        category: .body,
                        content: currentLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    ))
                    currentLines.removeAll()
                }
                currentTitle = trimmed.replacingOccurrences(of: "# ", with: "")
            } else {
                currentLines.append(line)
            }
        }

        if !currentLines.isEmpty {
            parsedChapters.append(BookChapter(
                title: currentTitle,
                category: .body,
                content: currentLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        if !parsedChapters.isEmpty {
            project.chapters.append(contentsOf: parsedChapters)
            selectedChapterID = parsedChapters.first?.id
        }
    }

    func exportPrintPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(project.title).pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var pageRect = CGRect(x: 0, y: 0, width: 432, height: 648)
        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &pageRect, nil) else { return }

        let bodyFont = NSFont(name: project.theme.nsFontName, size: 11) ?? NSFont.systemFont(ofSize: 11)
        let titleFont = NSFont(name: project.theme.nsFontName, size: 20) ?? NSFont.boldSystemFont(ofSize: 20)

        var pageNumber = 1
        for chapter in project.chapters where chapter.visibility != .ebookOnly {
            context.beginPDFPage(nil)
            let graphics = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: NSColor.black
            ]
            chapter.title.draw(in: CGRect(x: 54, y: 530, width: 324, height: 48), withAttributes: titleAttr)

            let formattedBody = chapter.content.replacingOccurrences(of: "\n***\n", with: "\n\n          \(project.sceneBreakSymbol)\n\n")
            let bodyAttr: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: NSColor.black
            ]
            formattedBody.draw(in: CGRect(x: 54, y: 64, width: 324, height: 450), withAttributes: bodyAttr)

            let footerAttr: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9),
                .foregroundColor: NSColor.darkGray
            ]
            "\(pageNumber)".draw(at: CGPoint(x: 210, y: 32), withAttributes: footerAttr)

            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
            pageNumber += 1
        }

        context.closePDF()
        do {
            try pdfData.write(to: url)
            onGoalOrSprintAlert?(
                NotchAlert(
                    leftIcon: "book.closed.fill",
                    leftColor: .orange,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: "Book PDF Exported",
                    subtitle: url.lastPathComponent,
                    fileURL: url
                )
            )
        } catch {
            NSLog("[WritingStudio] Failed to export PDF: %@", error.localizedDescription)
        }
    }

    func exportMarkdown() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(project.title).md"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var md = "# \(project.title)\n*by \(project.author)*\n\n"
        for chapter in project.chapters {
            md += "## \(chapter.title)\n\n\(chapter.content)\n\n---\n\n"
        }
        do {
            try md.write(to: url, atomically: true, encoding: .utf8)
            onGoalOrSprintAlert?(
                NotchAlert(
                    leftIcon: "doc.text.fill",
                    leftColor: .orange,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: "Markdown Exported",
                    subtitle: url.lastPathComponent,
                    fileURL: url
                )
            )
        } catch {
            NSLog("[WritingStudio] Failed to export Markdown: %@", error.localizedDescription)
        }
    }

    private func saveProject() {
        if let data = try? JSONEncoder().encode(project) {
            try? data.write(to: saveURL)
        }
    }
}

// MARK: - Live Writing Notch Wings View
struct LiveWritingWingsView: View {
    @ObservedObject var studio: WritingStudioManager
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "pencil.line")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.orange)
                Text("\(studio.wordsWrittenToday)w")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            .frame(width: 56, height: max(38, notchHeight))

            Spacer(minLength: notchWidth)

            Text(studio.isSprintRunning ? studio.sprintFormatted : "\(Int(studio.dailyProgressFraction * 100))%")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.orange)
                .frame(width: 56, height: max(38, notchHeight))
        }
    }
}

// MARK: - Full Atticus-Style 3-Pane Book Writing & Formatting Studio Window
struct BookStudioWindowView: View {
    @ObservedObject var studio: WritingStudioManager
    @State private var showFindBar = false

    private var selectedChapterIndex: Int? {
        studio.project.chapters.firstIndex(where: { $0.id == studio.selectedChapterID })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $studio.selectedChapterID) {
                ForEach(BookSectionCategory.allCases) { category in
                    Section(category.rawValue) {
                        ForEach(studio.project.chapters.filter { $0.category == category }) { chapter in
                            HStack {
                                Image(systemName: category.icon)
                                    .foregroundStyle(.orange)
                                    .font(.system(size: 11))
                                Text(chapter.title)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(chapter.wordCount)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .tag(chapter.id)
                            .contextMenu {
                                Button("Delete Section", role: .destructive) {
                                    studio.deleteChapter(chapter.id)
                                }
                            }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 270)
            .toolbar {
                ToolbarItemGroup {
                    Menu {
                        Button("New Chapter") { studio.addChapter(category: .body) }
                        Button("New Front Matter") { studio.addChapter(category: .frontMatter) }
                        Button("New Back Matter") { studio.addChapter(category: .backMatter) }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }

                    Button {
                        studio.importDocument()
                    } label: {
                        Label("Import .docx", systemImage: "square.and.arrow.down")
                    }
                    .help("Import .docx or Markdown")
                }
            }
        } detail: {
            HSplitView {
                VStack(spacing: 0) {
                    if showFindBar {
                        HStack(spacing: 8) {
                            TextField("Find...", text: $studio.searchQuery)
                                .textFieldStyle(.roundedBorder)
                            TextField("Replace...", text: $studio.replaceQuery)
                                .textFieldStyle(.roundedBorder)
                            Button("Replace All") {
                                studio.replaceAllInCurrentChapter()
                            }
                        }
                        .padding(8)
                        .background(Color(NSColor.controlBackgroundColor))
                    }

                    if let idx = selectedChapterIndex {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Chapter Title", text: $studio.project.chapters[idx].title)
                                .font(.system(size: 20, weight: .bold, design: studio.project.theme.fontDesign))
                                .textFieldStyle(.plain)

                            HStack(spacing: 12) {
                                TextField("Subtitle (Optional)", text: $studio.project.chapters[idx].subtitle)
                                    .font(.system(size: 12))
                                    .textFieldStyle(.plain)
                                    .foregroundStyle(.secondary)

                                Picker("Target", selection: $studio.project.chapters[idx].visibility) {
                                    ForEach(ExportTargetVisibility.allCases, id: \.self) { v in
                                        Text(v.rawValue).tag(v)
                                    }
                                }
                                .frame(width: 140)
                            }

                            Divider()

                            TextEditor(text: Binding(
                                get: { studio.project.chapters[idx].content },
                                set: { newVal in
                                    studio.project.chapters[idx].content = studio.applySmartQuotes(to: newVal)
                                }
                            ))
                            .font(.system(size: 14, design: studio.project.theme.fontDesign))
                            .lineSpacing(5)
                        }
                        .padding(20)
                    } else {
                        ContentUnavailableView("Select or Add a Chapter", systemImage: "book.closed")
                    }

                    HStack(spacing: 14) {
                        Text("Book: \(studio.totalWords) / \(studio.project.targetWordCount) words")
                            .font(.system(size: 11, design: .monospaced))

                        Divider().frame(height: 12)

                        Text("Today: \(studio.wordsWrittenToday) / \(studio.dailyWordGoal)w")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.orange)

                        Spacer()

                        if studio.isSprintRunning {
                            Button("Stop Sprint (\(studio.sprintFormatted))") {
                                studio.stopSprint()
                            }
                            .tint(.orange)
                        } else {
                            Button("15m Sprint") {
                                studio.startSprint(minutes: 15)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(NSColor.windowBackgroundColor))
                }
                .frame(minWidth: 360)

                VStack(spacing: 12) {
                    HStack {
                        Picker("Theme", selection: $studio.project.theme) {
                            ForEach(BookThemePreset.allCases) { preset in
                                Text(preset.rawValue).tag(preset)
                            }
                        }
                        .frame(width: 150)

                        Picker("Preview", selection: $studio.previewDevice) {
                            ForEach(PreviewDeviceMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)

                    HStack(spacing: 14) {
                        Toggle("Drop Caps", isOn: $studio.project.useDropCaps)
                        Toggle("Indent", isOn: $studio.project.indentParagraphs)
                        Toggle("Smart Quotes", isOn: $studio.smartQuotesEnabled)
                    }
                    .font(.system(size: 11))

                    Spacer(minLength: 4)

                    if let idx = selectedChapterIndex {
                        let chapter = studio.project.chapters[idx]
                        let isDark = studio.project.theme == .darkStudio
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                if !chapter.subtitle.isEmpty {
                                    Text(chapter.subtitle.uppercased())
                                        .font(.system(size: 9, weight: .semibold))
                                        .tracking(1.5)
                                        .foregroundStyle(isDark ? .orange : .secondary)
                                }

                                Text(chapter.title)
                                    .font(.system(size: 18, weight: .bold, design: studio.project.theme.fontDesign))
                                    .foregroundStyle(isDark ? .white : .black)
                                    .padding(.bottom, 6)

                                ForEach(Array(chapter.content.components(separatedBy: "\n\n").enumerated()), id: \.offset) { pIdx, para in
                                    let trimmed = para.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if trimmed == "***" {
                                        Text(studio.project.sceneBreakSymbol)
                                            .font(.system(size: 13, design: studio.project.theme.fontDesign))
                                            .foregroundStyle(isDark ? .white.opacity(0.7) : .secondary)
                                            .frame(maxWidth: .infinity, alignment: .center)
                                            .padding(.vertical, 6)
                                    } else if !trimmed.isEmpty {
                                        Text((studio.project.indentParagraphs && pIdx > 0 ? "    " : "") + trimmed)
                                            .font(.system(size: 12, design: studio.project.theme.fontDesign))
                                            .foregroundStyle(isDark ? .white.opacity(0.92) : .black.opacity(0.88))
                                            .lineSpacing(4)
                                    }
                                }
                            }
                            .padding(24)
                        }
                        .frame(width: studio.previewDevice.canvasSize.width, height: studio.previewDevice.canvasSize.height)
                        .background(isDark ? Color(red: 0.10, green: 0.10, blue: 0.12) : Color(red: 0.99, green: 0.98, blue: 0.95))
                        .cornerRadius(12)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                    }

                    Spacer(minLength: 4)
                }
                .frame(minWidth: 360, maxWidth: 460)
                .background(Color(NSColor.underPageBackgroundColor))
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    showFindBar.toggle()
                } label: {
                    Label("Find", systemImage: "magnifyingglass")
                }

                Menu {
                    Button("Export Print-Ready PDF (6×9)") {
                        studio.exportPrintPDF()
                    }
                    Button("Export Markdown (.md)") {
                        studio.exportMarkdown()
                    }
                } label: {
                    Label("Export Book", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}
