import Foundation
import Testing

@testable import HeraclesApp

/// PDFs drawn here, written to a throwaway folder, for the tests that read
/// or show one.
struct SamplePDFFiles {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-pdf-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    static let timetable = SamplePDF.timetable

    func write(
        _ name: String = "Ferry timetable.pdf", pages: [[String]] = timetable, password: String? = nil, allowsCopying: Bool = true
    ) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try SamplePDF.data(pages: pages, password: password, allowsCopying: allowsCopying).write(to: file)
        return file
    }
}

struct PDFReadingTests {
    let files: SamplePDFFiles

    init() throws {
        files = try SamplePDFFiles()
    }

    @Test func eachPagesTextIsReadInOrder() throws {
        let reading = try #require(PDFReader.read(try files.write()))
        #expect(reading.pages.count == 3)
        #expect(reading.pages[0].hasPrefix("Ferry timetable"))
        #expect(reading.pages[1].contains("Midday 12:15"))
        #expect(reading.pages[1].split(separator: "\n").map(String.init) == ["Weekdays", "Morning 07:40", "Midday 12:15"])
        #expect(reading.copyable)
        #expect(!reading.locked)
    }

    @Test func aLockedPDFIsReadAsHavingNoText() throws {
        let reading = try #require(PDFReader.read(try files.write(password: "harbour")))
        #expect(reading.pages.isEmpty)
        #expect(reading.locked)
        #expect(!reading.copyable)
    }

    @Test func aPDFThatForbidsCopyingIsStillRead() throws {
        let reading = try #require(PDFReader.read(try files.write(allowsCopying: false)))
        #expect(reading.pages.first?.contains("Winter sailings") == true)
        #expect(!reading.copyable)
        #expect(!reading.locked)
    }

    @Test func aFileThatIsNoPDFIsNotRead() throws {
        let impostor = files.folder.appendingPathComponent("x.pdf")
        try Data("hello".utf8).write(to: impostor)
        #expect(PDFReader.read(impostor) == nil)
        #expect(PDFReader.read(files.folder.appendingPathComponent("missing.pdf")) == nil)
    }

    @Test func readingStopsAtTheLimit() throws {
        let pages = (1...5).map { ["Page \($0)", String(repeating: "word ", count: 20)] }
        let reading = try #require(PDFReader.read(try files.write(pages: pages), textLimit: 100))
        #expect(reading.pages.count >= 1)
        #expect(reading.pages.count < 5)
    }

    @Test func aPageIsCutBeforeItIsHandedOver() throws {
        // The core keeps no more than this of a page. A PDF of a few
        // kilobytes can say its one page holds megabytes of text, and none
        // of that should cross to the core to be thrown away there.
        #expect(PDFReader.pageLimit == 256 * 1024)
        let reading = try #require(PDFReader.read(try files.write(), pageLimit: 20))
        #expect(reading.pages.count == 3)
        #expect(reading.pages.allSatisfy { $0.utf8.count <= 20 })
        #expect(reading.pages[0] == "Ferry timetable\nMorn")
        // The cut never falls inside a letter.
        #expect(PDFReader.cut("ééééé", toBytes: 5) == "éé")
        #expect(PDFReader.cut("ferry", toBytes: 5) == "ferry")
        #expect(PDFReader.cut("ferry", toBytes: 0) == "")
        #expect(PDFReader.cut("👨‍👩‍👧 family", toBytes: 6) == "", "nor inside one that is several joined")
    }

    @Test func aPageWithNothingOnItKeepsItsPlace() throws {
        let reading = try #require(PDFReader.read(try files.write(pages: [["One"], [], ["Three"]])))
        #expect(reading.pages.count == 3)
        #expect(reading.pages[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(reading.pages[2].contains("Three"))
    }

    @Test func theSampleBeginsAsEveryPDFDoes() {
        // The core looks for this before it keeps a file.
        #expect(SamplePDF.data(pages: [["x"]]).prefix(5) == Data("%PDF-".utf8))
    }
}
