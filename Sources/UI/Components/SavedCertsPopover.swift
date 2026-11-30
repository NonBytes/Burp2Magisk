import Cocoa

// MARK: - SavedCertsPopoverController

/// Popover showing locally archived CA certificates with one-click restore and
/// per-row delete controls.
final class SavedCertsPopoverController: NSViewController {
    var onSelect: ((SavedCertStore.Entry) -> Void)?
    var onDelete: ((String) -> Void)?
    var onClearAll: (() -> Void)?

    private var entries: [SavedCertStore.Entry] = []
    private let listStack = NSStackView()
    private let clearAllButton = NSButton(title: "Clear All", target: nil, action: nil)
    private let emptyLabel = NSTextField(labelWithString: "No saved certificates")

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 180))
        view = root

        let header = Theme.microLabel("Saved Certificates")
        header.translatesAutoresizingMaskIntoConstraints = false

        clearAllButton.isBordered = false
        clearAllButton.font = .systemFont(ofSize: 11, weight: .medium)
        clearAllButton.contentTintColor = .secondaryLabelColor
        clearAllButton.target = self
        clearAllButton.action = #selector(handleClearAll)
        clearAllButton.translatesAutoresizingMaskIntoConstraints = false

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(header)
        root.addSubview(clearAllButton)
        root.addSubview(listStack)
        root.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 360),
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            clearAllButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            clearAllButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            listStack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            listStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            listStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            listStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),

            emptyLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            emptyLabel.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            emptyLabel.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -18),
        ])

        rebuildRows()
    }

    func update(entries: [SavedCertStore.Entry]) {
        self.entries = entries
        if isViewLoaded { rebuildRows() }
    }

    private func rebuildRows() {
        for subview in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        emptyLabel.isHidden = !entries.isEmpty
        clearAllButton.isHidden = entries.count < 2

        for entry in entries {
            let row = SavedCertItemRow(title: entry.displayTitle)
            row.onSelect = { [weak self] in self?.onSelect?(entry) }
            row.onDelete = { [weak self] in self?.onDelete?(entry.id) }
            row.translatesAutoresizingMaskIntoConstraints = false
            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
        }
        view.layoutSubtreeIfNeeded()
        preferredContentSize = NSSize(width: 360, height: max(84, view.fittingSize.height))
    }

    @objc private func handleClearAll() {
        onClearAll?()
    }
}

private final class SavedCertItemRow: NSView {
    var onSelect: (() -> Void)?
    var onDelete: (() -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isHovered = false { didSet { needsDisplay = true } }

    private let selectButton = NSButton(title: "", target: nil, action: nil)
    private let deleteButton = NSButton(
        image: NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")!,
        target: nil, action: nil)

    init(title: String) {
        super.init(frame: .zero)
        selectButton.isBordered = false
        selectButton.alignment = .left
        selectButton.lineBreakMode = .byTruncatingMiddle
        selectButton.font = .systemFont(ofSize: 12, weight: .medium)
        selectButton.title = title
        selectButton.toolTip = title
        selectButton.target = self
        selectButton.action = #selector(handleSelect)
        selectButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        deleteButton.isBordered = false
        deleteButton.imagePosition = .imageOnly
        deleteButton.imageScaling = .scaleProportionallyDown
        deleteButton.contentTintColor = .secondaryLabelColor
        deleteButton.setAccessibilityLabel("Delete saved certificate")
        deleteButton.toolTip = "Delete saved certificate"
        deleteButton.target = self
        deleteButton.action = #selector(handleDelete)

        selectButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(selectButton)
        addSubview(deleteButton)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            selectButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            selectButton.trailingAnchor.constraint(
                equalTo: deleteButton.leadingAnchor, constant: -6),
            selectButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            deleteButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            deleteButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: 20),
            deleteButton.heightAnchor.constraint(equalToConstant: 20),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func draw(_ dirtyRect: NSRect) {
        guard isHovered else { return }
        let path = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        Theme.accentSoft.setFill()
        path.fill()
    }

    @objc private func handleSelect() { onSelect?() }
    @objc private func handleDelete() { onDelete?() }
}
