import CoreGraphics
import CoreText
import Foundation

/// A PDF drawn here, for the pictures, the checks and the tests: nothing
/// that reads or shows a PDF is ever tried on a file of the person's own.
enum SamplePDF {
    /// Three pages of a ferry timetable. "Morning" is on every page, and
    /// "Midday 12:15" on the second only.
    static let timetable: [[String]] = [
        ["Ferry timetable", "Morning 07:40", "Winter sailings from the harbour"],
        ["Weekdays", "Morning 07:40", "Midday 12:15"],
        ["Sundays", "Morning 09:10", "No sailing after dark"],
    ]

    /// A PDF with one US Letter page for each list of lines, set in
    /// 12-point Helvetica from the top. With a password it opens locked.
    /// With `allowsCopying` false it opens, and says its text may not be
    /// copied.
    static func data(pages: [[String]], password: String? = nil, allowsCopying: Bool = true) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        var info: [CFString: Any] = [:]
        if let password {
            info[kCGPDFContextUserPassword] = password
            info[kCGPDFContextOwnerPassword] = password
        }
        if !allowsCopying {
            // A restriction is kept by an owner's password, and none is
            // needed to open the file.
            info[kCGPDFContextOwnerPassword] = "owner"
            info[kCGPDFContextAllowsCopying] = false
        }
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary)
        else { return Data() }
        let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        for lines in pages {
            context.beginPDFPage(nil)
            var baseline: CGFloat = 720
            for line in lines {
                let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
                let set = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes))
                context.textPosition = CGPoint(x: 72, y: baseline)
                CTLineDraw(set, context)
                baseline -= 18
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}
