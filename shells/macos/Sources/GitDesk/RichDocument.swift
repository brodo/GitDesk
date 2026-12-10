// An issue's text as a document of the core, its blocks and their runs
// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md), held in an attributed string
// as the rich text editor shows it, and read back from one (docs/ux/macos-conventions.md, "A text
// edited in place"). What a text means is held apart from how it looks: each paragraph carries its
// block as `.richBlock`, a `BlockStyle`, and each character its styles as `.richBold`,
// `.richItalic`, `.richStrike`, `.richCode` and `.richLink`; `RichText.restyle` draws them as
// fonts, colors and paragraph styles, which nothing reads back.

import AppKit
import CGitDesk

/// A text with its styles, as the core's `gd_Run`.
struct RichRun: Equatable {
    var text: String
    var bold = false
    var italic = false
    var strike = false
    var code = false
    /// The address the text links to; empty for none.
    var link = ""
    /// What the text refers to, in a document read, and what a click on it sends; none in one
    /// edited (`gd_Run.reference`).
    var reference = GD_ReferenceKind_none
    var refersTo = ""

    /// Whether `other` has the same styles. Two references are never joined.
    func styled(as other: RichRun) -> Bool {
        bold == other.bold && italic == other.italic && strike == other.strike && code == other.code
            && link == other.link && reference == GD_ReferenceKind_none && other.reference == GD_ReferenceKind_none
    }
}

/// A block of a document, as the core's `gd_Block`.
struct RichBlock: Equatable {
    var kind: gd_BlockKind
    var level: UInt32 = 0
    var listDepth: UInt32 = 0
    var quoteDepth: UInt32 = 0
    var marker: gd_ListMarker = GD_ListMarker_bullet
    var number: UInt32 = 0
    var language = ""
    /// A table's cell's row, column and its column's alignment
    /// (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md).
    var row: UInt32 = 0
    var column: UInt32 = 0
    var columnAlign: gd_ColumnAlign = GD_ColumnAlign_none
    /// The block of the text as read that this one is, as the core named it; nil for a block the
    /// person made.
    var readFrom: UInt32?
    var runs: [RichRun] = []

    /// The blocks of a document of the core, their runs of the same styles joined.
    static func blocks(of document: gd_Document) -> [RichBlock] {
        list(document.blocks, document.blocks_len).map { block in
            RichBlock(kind: block.kind, level: block.level, listDepth: block.listDepth, quoteDepth: block.quoteDepth,
                      marker: block.marker, number: block.number, language: text(block.language),
                      row: block.row, column: block.column, columnAlign: block.columnAlign,
                      readFrom: optional(block.has_readFrom, block.readFrom),
                      runs: joined(list(block.runs, block.runs_len).map {
                          RichRun(text: text($0.text), bold: $0.bold != 0, italic: $0.italic != 0,
                                  strike: $0.strike != 0, code: $0.code != 0, link: text($0.link),
                                  reference: $0.reference, refersTo: text($0.refersTo))
                      }))
        }
    }

    /// `runs` with the neighbours of the same styles joined, and none empty.
    static func joined(_ runs: [RichRun]) -> [RichRun] {
        var out: [RichRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = out.last, last.styled(as: run) {
                out[out.count - 1].text += run.text
            } else {
                out.append(run)
            }
        }
        return out
    }
}

extension NSAttributedString.Key {
    /// The block of a paragraph, a `BlockStyle`, the same object over every paragraph of a code
    /// block or of what the editor doesn't know.
    static let richBlock = NSAttributedString.Key("GitDeskRichBlock")
    static let richBold = NSAttributedString.Key("GitDeskRichBold")
    static let richItalic = NSAttributedString.Key("GitDeskRichItalic")
    static let richStrike = NSAttributedString.Key("GitDeskRichStrike")
    static let richCode = NSAttributedString.Key("GitDeskRichCode")
    /// The address of a link, a `String`.
    static let richLink = NSAttributedString.Key("GitDeskRichLink")
}

/// What a paragraph is: a block of the document without its runs. Its identity is the block's: the
/// paragraphs of a code block share one, and a paragraph that comes to share another's, as Return
/// splits one, is given the block that follows it (`next`), which was read from none.
final class BlockStyle: NSObject {
    let shape: RichBlock

    init(_ shape: RichBlock) {
        var shape = shape
        shape.runs = []
        self.shape = shape
    }

    /// A paragraph made by the person.
    static func paragraph(listDepth: UInt32 = 0, quoteDepth: UInt32 = 0) -> BlockStyle {
        BlockStyle(RichBlock(kind: GD_BlockKind_paragraph, listDepth: listDepth, quoteDepth: quoteDepth))
    }

    var kind: gd_BlockKind { shape.kind }

    /// A block whose lines are paragraphs of the text: a code block, and what the editor doesn't
    /// know, which are edited as plain text.
    var multiline: Bool { kind == GD_BlockKind_codeBlock || kind == GD_BlockKind_opaque }

    /// A cell of a table's header row, whose text is bold in its grid (RichTable.swift).
    var headerCell: Bool { kind == GD_BlockKind_tableCell && shape.row == 0 }

    /// This block changed by `change`, read from the same block.
    func with(_ change: (inout RichBlock) -> Void) -> BlockStyle {
        var shape = shape
        change(&shape)
        return BlockStyle(shape)
    }

    /// The block Return makes after this one: an item of the same list, a paragraph after the
    /// others, read from none.
    var next: BlockStyle {
        with { shape in
            shape.readFrom = nil
            switch shape.kind {
            case GD_BlockKind_listItem:
                if shape.marker == GD_ListMarker_taskDone { shape.marker = GD_ListMarker_task }
                if shape.marker == GD_ListMarker_number { shape.number += 1 }
            case GD_BlockKind_heading, GD_BlockKind_rule, GD_BlockKind_tableCell:
                shape = RichBlock(kind: GD_BlockKind_paragraph, listDepth: shape.listDepth,
                                  quoteDepth: shape.quoteDepth)
            default: break
            }
        }
    }
}

/// The attachment that stands for a line that divides: one character, as wide as the line.
final class RuleAttachment: NSTextAttachment {
    @MainActor
    static func made() -> RuleAttachment {
        let rule = RuleAttachment(data: nil, ofType: nil)
        rule.attachmentCell = RuleCell()
        return rule
    }

    /// A hairline in the separator's color across the line.
    final class RuleCell: NSTextAttachmentCell {
        override func cellFrame(for _: NSTextContainer, proposedLineFragment line: NSRect, glyphPosition _: NSPoint,
                                characterIndex _: Int) -> NSRect {
            NSRect(x: 0, y: -4, width: max(line.width - 12, 10), height: 17)
        }

        override func draw(withFrame frame: NSRect, in _: NSView?) {
            NSColor.separatorColor.setFill()
            NSRect(x: frame.minX, y: frame.midY.rounded(), width: frame.width, height: 1).fill()
        }

        override func wantsToTrackMouse() -> Bool {
            false
        }
    }
}

/// The mapping between the core's document and the editor's text.
enum RichText {
    /// The character that breaks a line within a paragraph, a run's line feed.
    static let lineBreak = "\u{2028}"
    static let attachment = "\u{FFFC}"
    /// The keys of the styles of a text.
    static let inline: [NSAttributedString.Key] = [.richBold, .richItalic, .richStrike, .richCode, .richLink]

    /// The paragraphs of `string`: each range with its line feed, and without it.
    static func paragraphs(_ string: NSString) -> [(whole: NSRange, content: NSRange)] {
        var out: [(NSRange, NSRange)] = []
        var at = 0
        while at < string.length {
            var start = 0, end = 0, contentEnd = 0
            string.getParagraphStart(&start, end: &end, contentsEnd: &contentEnd, for: NSRange(location: at, length: 0))
            out.append((NSRange(location: start, length: end - start),
                        NSRange(location: start, length: contentEnd - start)))
            at = end
        }
        return out
    }

    /// The text of `blocks`, each a paragraph or, a code block's and what the editor doesn't know,
    /// as many as it has lines, drawn as `restyle` draws it; the cells of each table one paragraph
    /// of a `TableAttachment`, which carries the block the table shares.
    @MainActor
    static func attributed(_ blocks: [RichBlock]) -> NSTextStorage {
        let out = NSTextStorage()
        let pieces = RichPiece.pieces(blocks)
        for (place, shown) in pieces.enumerated() {
            let style: BlockStyle
            let piece = NSMutableAttributedString()
            switch shown {
            case .table(let cells):
                let table = TableAttachment(RichTableModel(cells))
                style = table.style
                piece.append(NSAttributedString(attachment: table))
            case .block(let block):
                style = BlockStyle(block)
                if style.multiline {
                    piece.append(NSAttributedString(string: block.runs.map(\.text).joined()))
                } else if block.kind == GD_BlockKind_rule {
                    piece.append(NSAttributedString(attachment: RuleAttachment.made()))
                } else {
                    for run in block.runs { piece.append(text(of: run)) }
                }
            }
            if place < pieces.count - 1 { piece.append(NSAttributedString(string: "\n")) }
            piece.addAttribute(.richBlock, value: style, range: NSRange(location: 0, length: piece.length))
            out.append(piece)
        }
        restyle(out)
        return out
    }

    /// The attributes that say the styles of `run`.
    static func styles(of run: RichRun) -> [NSAttributedString.Key: Any] {
        var styles: [NSAttributedString.Key: Any] = [:]
        if run.bold { styles[.richBold] = true }
        if run.italic { styles[.richItalic] = true }
        if run.strike { styles[.richStrike] = true }
        if run.code { styles[.richCode] = true }
        if !run.link.isEmpty { styles[.richLink] = run.link }
        return styles
    }

    /// The text of `run` with its styles: its words, a line broken within it a line separator, or
    /// for a reference its chip, one character (ReferenceChip.swift).
    @MainActor
    static func text(of run: RichRun) -> NSMutableAttributedString {
        guard run.reference != GD_ReferenceKind_none else {
            return NSMutableAttributedString(string: run.text.replacingOccurrences(of: "\n", with: lineBreak),
                                             attributes: styles(of: run))
        }
        let chip = NSMutableAttributedString(attachment: ReferenceChip(run))
        chip.addAttributes(styles(of: run), range: NSRange(location: 0, length: chip.length))
        return chip
    }

    /// The tables whose characters are within `range` of `text`.
    @MainActor
    static func tables(in text: NSAttributedString, _ range: NSRange) -> [TableAttachment] {
        var out: [TableAttachment] = []
        text.enumerateAttribute(.attachment, in: range) { value, _, _ in
            if let table = value as? TableAttachment { out.append(table) }
        }
        return out
    }

    /// The blocks `text` holds, with `trailing`, the block of the typing, for its last paragraph
    /// where that has no character: an item of a list just begun. A table is its cells, read from
    /// its grid; text in its line, as an edit may leave it there, a paragraph after it.
    @MainActor
    static func blocks(of text: NSAttributedString, trailing: BlockStyle?) -> [RichBlock] {
        let string = text.string as NSString
        var out: [RichBlock] = []
        var last: BlockStyle?
        for (whole, content) in paragraphs(string) {
            let style = text.attribute(.richBlock, at: whole.location, effectiveRange: nil) as? BlockStyle
                ?? .paragraph()
            let line = string.substring(with: content)
            let tables = tables(in: text, content)
            if !tables.isEmpty {
                for table in tables { out += table.grid.blocks() }
                var rest = tables[0].style.next.shape
                rest.runs = runs(of: text, in: content)
                if !rest.runs.isEmpty { out.append(rest) }
            } else if style.kind == GD_BlockKind_tableCell {
                var block = style.next.shape
                block.runs = runs(of: text, in: content)
                out.append(block)
            } else if style.multiline {
                if let previous = last, previous === style {
                    let runs = out[out.count - 1].runs
                    out[out.count - 1].runs = [RichRun(text: (runs.first?.text ?? "") + "\n" + line)]
                } else {
                    var block = style.shape
                    block.runs = line.isEmpty ? [] : [RichRun(text: line)]
                    out.append(block)
                }
            } else {
                var block = style.shape
                if style.kind != GD_BlockKind_rule { block.runs = runs(of: text, in: content) }
                out.append(block)
            }
            last = style
        }
        if string.length == 0 || string.hasSuffix("\n"), var trailing {
            if trailing.kind == GD_BlockKind_tableCell { trailing = trailing.next }
            if trailing.multiline, let previous = last, previous === trailing {
                out[out.count - 1].runs = [RichRun(text: (out[out.count - 1].runs.first?.text ?? "") + "\n")]
            } else {
                out.append(trailing.shape)
            }
        }
        return out
    }

    /// The runs of `text` within `range`, a line broken within it a line feed.
    static func runs(of text: NSAttributedString, in range: NSRange) -> [RichRun] {
        var runs: [RichRun] = []
        text.enumerateAttributes(in: range) { attributes, part, _ in
            let words = (text.string as NSString).substring(with: part)
                .replacingOccurrences(of: lineBreak, with: "\n").replacingOccurrences(of: attachment, with: "")
            runs.append(RichRun(text: words, bold: attributes[.richBold] != nil, italic: attributes[.richItalic] != nil,
                                strike: attributes[.richStrike] != nil, code: attributes[.richCode] != nil,
                                link: attributes[.richLink] as? String ?? ""))
        }
        return RichBlock.joined(runs)
    }

    /// Makes each paragraph of `storage` hold one block, after an edit: a paragraph with none takes
    /// a paragraph's, one that shares the block of a paragraph before it the block after it,
    /// unless both are lines of one code block; a line that divides with text is a paragraph, and a
    /// code block holds no styles. A numbered item is numbered after the item before it. The line of
    /// a table holds the table's block, and no other paragraph a cell's.
    @MainActor
    static func normalize(_ storage: NSTextStorage) {
        let string = storage.string as NSString
        var seen = Set<ObjectIdentifier>()
        var previous: BlockStyle?
        var numbers: [UInt32: UInt32] = [:]
        for (whole, content) in paragraphs(string) {
            var style: BlockStyle?
            storage.enumerateAttribute(.richBlock, in: whole) { value, _, stop in
                if let value = value as? BlockStyle {
                    style = value
                    stop.pointee = true
                }
            }
            var made = style ?? .paragraph()
            if let table = tables(in: storage, content).first {
                made = table.style
            } else if made.kind == GD_BlockKind_tableCell {
                made = made.next
            } else if seen.contains(ObjectIdentifier(made)), !(made.multiline && previous === made) {
                made = made.next
            }
            if made.kind == GD_BlockKind_rule, string.substring(with: content) != attachment {
                made = made.with { $0 = RichBlock(kind: GD_BlockKind_paragraph, listDepth: $0.listDepth,
                                                  quoteDepth: $0.quoteDepth, readFrom: $0.readFrom) }
            }
            made = numbered(made, &numbers)
            var uniform = true
            storage.enumerateAttribute(.richBlock, in: whole) { value, _, stop in
                if (value as? BlockStyle) !== made {
                    uniform = false
                    stop.pointee = true
                }
            }
            if !uniform { storage.addAttribute(.richBlock, value: made, range: whole) }
            if made.multiline {
                for key in inline { storage.removeAttribute(key, range: whole) }
            }
            seen.insert(ObjectIdentifier(made))
            previous = made
        }
    }

    /// `style` with the number that follows the item before it at its depth, as a forge numbers a
    /// list: the first item of a list keeps its own. `numbers` holds the last number at each depth
    /// of the list `style` is in.
    static func numbered(_ style: BlockStyle, _ numbers: inout [UInt32: UInt32]) -> BlockStyle {
        let depth = style.shape.listDepth
        numbers = numbers.filter { $0.key <= depth && depth > 0 }
        guard style.kind == GD_BlockKind_listItem else {
            numbers[depth] = nil
            return style
        }
        guard style.shape.marker == GD_ListMarker_number else {
            numbers[depth] = nil
            return style
        }
        let number = numbers[depth].map { $0 + 1 } ?? max(style.shape.number, 1)
        numbers[depth] = number
        return number == style.shape.number ? style : style.with { $0.number = number }
    }

    // ---- how it looks ----

    static let bodySize = NSFont.systemFontSize
    /// A heading's size by its level, the largest smaller than the issue's title.
    static func headingSize(_ level: UInt32) -> CGFloat {
        [17, 15, 14, 13, 13, 13][Int(min(max(level, 1), 6)) - 1]
    }

    /// How far a level of a list and of a quote indents.
    static let listIndent: CGFloat = 22
    static let quoteIndent: CGFloat = 16
    /// How far the text of a code block stands in from its fill.
    static let codeInset: CGFloat = 8

    /// Where the text of a paragraph of `style` starts.
    static func indent(of style: BlockStyle) -> CGFloat {
        CGFloat(style.shape.quoteDepth) * quoteIndent + CGFloat(style.shape.listDepth) * listIndent
            + (style.multiline && style.kind == GD_BlockKind_codeBlock ? codeInset : 0)
    }

    /// The font of a text of `style` with its styles.
    static func font(_ style: BlockStyle, bold: Bool, italic: Bool, code: Bool) -> NSFont {
        let heading = style.kind == GD_BlockKind_heading
        let size = heading ? headingSize(style.shape.level) : style.multiline ? bodySize - 1 : bodySize
        let weight: NSFont.Weight = heading || bold || style.headerCell ? .bold : .regular
        var font = style.multiline || code ? NSFont.monospacedSystemFont(ofSize: style.multiline ? size : size - 1,
                                                                         weight: weight == .bold ? .semibold : weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
        if italic {
            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        return font
    }

    /// The paragraph style of a paragraph of `style`, `next` the block of the paragraph after it.
    static func paragraphStyle(_ style: BlockStyle, next: BlockStyle?, first: Bool) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        let indent = indent(of: style)
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = indent
        if style.kind == GD_BlockKind_codeBlock { paragraph.tailIndent = -codeInset }
        let listed = { (block: BlockStyle) in block.shape.listDepth > 0 }
        if let next, next === style {
            paragraph.paragraphSpacing = 0
        } else if let next, listed(style), listed(next) {
            paragraph.paragraphSpacing = 3
        } else {
            paragraph.paragraphSpacing = style.kind == GD_BlockKind_codeBlock || next?.kind == GD_BlockKind_codeBlock
                ? 12 : 8
        }
        if style.kind == GD_BlockKind_heading, !first { paragraph.paragraphSpacingBefore = 4 }
        return paragraph
    }

    /// The attributes a text of `style` with `styles` is drawn with.
    static func looks(_ style: BlockStyle, _ styles: [NSAttributedString.Key: Any], next: BlockStyle?,
                      first: Bool) -> [NSAttributedString.Key: Any] {
        var looks: [NSAttributedString.Key: Any] = [
            .font: font(style, bold: styles[.richBold] != nil, italic: styles[.richItalic] != nil,
                        code: styles[.richCode] != nil),
            .paragraphStyle: paragraphStyle(style, next: next, first: first),
            .foregroundColor: style.kind == GD_BlockKind_opaque ? NSColor.secondaryLabelColor : NSColor.textColor,
        ]
        if styles[.richStrike] != nil { looks[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        // A chip draws its own fill, a path written as code too.
        if styles[.richCode] != nil, !(styles[.attachment] is ReferenceChip) {
            looks[.backgroundColor] = NSColor.quaternarySystemFill
        }
        if let link = styles[.richLink] as? String {
            looks[.foregroundColor] = NSColor.linkColor
            looks[.underlineStyle] = NSUnderlineStyle.single.rawValue
            looks[.toolTip] = link
        }
        return looks
    }

    /// The keys `looks` sets, which `restyle` takes away where it doesn't.
    static let drawn: [NSAttributedString.Key] = [.strikethroughStyle, .backgroundColor, .underlineStyle,
                                                          .toolTip, .link, .shadow, .obliqueness, .expansion,
                                                          .kern, .baselineOffset, .superscript, .strokeWidth]

    /// Draws each paragraph of `storage` as its block and each text as its styles.
    static func restyle(_ storage: NSTextStorage) {
        let string = storage.string as NSString
        let all = paragraphs(string)
        let styles = all.map {
            storage.attribute(.richBlock, at: $0.whole.location, effectiveRange: nil) as? BlockStyle
        }
        storage.beginEditing()
        for (place, (whole, _)) in all.enumerated() {
            let style = styles[place] ?? .paragraph()
            let next = place + 1 < styles.count ? styles[place + 1] : nil
            for key in drawn { storage.removeAttribute(key, range: whole) }
            storage.enumerateAttributes(in: whole) { attributes, part, _ in
                storage.addAttributes(looks(style, attributes, next: next, first: place == 0), range: part)
            }
        }
        storage.endEditing()
    }

    /// The attributes text typed in a paragraph of `style` takes, with `styles`.
    static func typing(_ style: BlockStyle, _ styles: [NSAttributedString.Key: Any],
                       first: Bool) -> [NSAttributedString.Key: Any] {
        var typing = style.multiline ? [:] : styles.filter { inline.contains($0.key) }
        typing[.richBlock] = style
        return typing.merging(looks(style, typing, next: nil, first: first)) { $1 }
    }

    /// `pasted` reduced to what the editor knows: bold and italic from its fonts' traits, code
    /// from a monospaced font, text struck through, and links; its paragraphs take no block of
    /// their own, and an image, a font, a color and the rest are left out.
    static func reduced(_ pasted: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString()
        pasted.enumerateAttributes(in: NSRange(location: 0, length: pasted.length)) { attributes, range, _ in
            let words = (pasted.string as NSString).substring(with: range)
                .replacingOccurrences(of: attachment, with: "")
            guard !words.isEmpty else { return }
            var styles: [NSAttributedString.Key: Any] = [:]
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                if traits.contains(.bold) { styles[.richBold] = true }
                if traits.contains(.italic) { styles[.richItalic] = true }
                if traits.contains(.monoSpace) { styles[.richCode] = true }
            }
            if let strike = attributes[.strikethroughStyle] as? Int, strike != 0 { styles[.richStrike] = true }
            if let link = attributes[.link] {
                styles[.richLink] = (link as? URL)?.absoluteString ?? link as? String
            }
            out.append(NSAttributedString(string: words, attributes: styles))
        }
        return out
    }
}
