import AppKit

/// Nízky skrolovateľný výpis výstupu rsyncu v spodnej časti okna.
/// Rozumie znaku \r, ktorým rsync prepisuje riadok s priebehom – ako terminál.
final class LogPane: NSView {
    static let preferredHeight: CGFloat = 68 // približne 4 riadky

    private let scroll = NSScrollView()
    private let text = NSTextView()
    private var lineStart = 0
    private var pendingReturn = false
    private let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
        .foregroundColor: NSColor.labelColor,
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)

        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.drawsBackground = true
        text.backgroundColor = .textBackgroundColor
        text.textContainerInset = NSSize(width: 4, height: 4)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.minSize = NSSize(width: 0, height: 0)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 5
        scroll.layer?.borderWidth = 1
        scroll.layer?.borderColor = NSColor.separatorColor.cgColor
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        scroll.layer?.borderColor = NSColor.separatorColor.cgColor
    }

    func clear() {
        text.textStorage?.setAttributedString(NSAttributedString())
        lineStart = 0
        pendingReturn = false
    }

    func append(_ chunk: String) {
        guard !chunk.isEmpty, let storage = text.textStorage else { return }
        let visible = scroll.documentVisibleRect
        let atBottom = visible.maxY >= text.bounds.height - 24

        storage.beginEditing()
        var run = ""
        func flush() {
            guard !run.isEmpty else { return }
            if pendingReturn {
                // Po \r nový text prepíše rozpísaný riadok.
                storage.deleteCharacters(in: NSRange(location: lineStart, length: storage.length - lineStart))
                pendingReturn = false
            }
            storage.append(NSAttributedString(string: run, attributes: attributes))
            run = ""
        }
        for character in chunk {
            if character == "\n" || character == "\r\n" {
                flush()
                pendingReturn = false
                storage.append(NSAttributedString(string: "\n", attributes: attributes))
                lineStart = storage.length
            } else if character == "\r" {
                flush()
                pendingReturn = true
            } else {
                run.append(character)
            }
        }
        flush()

        // Strop, aby dlhý prenos nezahltil pamäť: staršiu polovicu zahodíme.
        if storage.length > 300_000 {
            let cut = (storage.string as NSString).range(of: "\n", options: [],
                                                         range: NSRange(location: 150_000, length: storage.length - 150_000))
            let remove = cut.location == NSNotFound ? 150_000 : cut.location + 1
            storage.deleteCharacters(in: NSRange(location: 0, length: remove))
            lineStart = max(0, lineStart - remove)
        }
        storage.endEditing()

        if atBottom { text.scrollToEndOfDocument(nil) }
    }
}
