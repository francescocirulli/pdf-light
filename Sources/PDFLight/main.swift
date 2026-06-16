import AppKit
import PDFKit
import UniformTypeIdentifiers

private let appName = "PDF Light"

private extension NSToolbarItem.Identifier {
    static let pdfLightSidebar = NSToolbarItem.Identifier("PDFLight.sidebar")
    static let pdfLightNavigation = NSToolbarItem.Identifier("PDFLight.navigation")
    static let pdfLightPage = NSToolbarItem.Identifier("PDFLight.page")
    static let pdfLightFind = NSToolbarItem.Identifier("PDFLight.find")
    static let pdfLightZoom = NSToolbarItem.Identifier("PDFLight.zoom")
    static let pdfLightFit = NSToolbarItem.Identifier("PDFLight.fit")
    static let pdfLightRotate = NSToolbarItem.Identifier("PDFLight.rotate")
}

final class PDFWindowController: NSWindowController, NSWindowDelegate {
    private enum FitMode {
        case automatic
        case page
        case width
        case none
    }

    private let pdfDocument: PDFDocument
    private let pdfView = PDFView()
    private let readerStack = NSStackView()
    private let thumbnailScrollView = NSScrollView()
    private let thumbnailView = PDFThumbnailView()
    private let findBar = NSVisualEffectView()
    private let searchField = NSSearchField()
    private let matchLabel = NSTextField(labelWithString: "")
    private let pageField = NSTextField(string: "1")
    private let pageCountLabel = NSTextField(labelWithString: "/ 1")
    private let zoomLabel = NSTextField(labelWithString: "100%")

    private var searchResults: [PDFSelection] = []
    private var searchIndex = -1
    private var pendingSearch: DispatchWorkItem?
    private var sidebarVisible = false
    private var fitMode: FitMode = .width

    var onClose: ((PDFWindowController) -> Void)?

    var isFindVisible: Bool {
        !findBar.isHidden
    }

    init(url: URL, document: PDFDocument) {
        self.pdfDocument = document

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 80, y: 80, width: 1180, height: 840)
        let window = NSWindow(
            contentRect: screenFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        super.init(window: window)

        window.title = url.lastPathComponent
        window.tabbingMode = .preferred
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 720, height: 480)
        window.collectionBehavior = [.fullScreenPrimary]
        window.setFrame(screenFrame, display: false)

        configurePDFView()
        configureContentView()
        configureToolbar()
        observePDFView()

        if let firstPage = pdfDocument.page(at: 0) {
            pdfView.go(to: firstPage)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.fitWidth(nil)
            if let firstPage = self.pdfDocument.page(at: 0) {
                self.pdfView.go(to: firstPage)
            }
            self.updateStatus()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        pendingSearch?.cancel()
    }

    func windowDidResize(_ notification: Notification) {
        if fitMode == .page || fitMode == .width || fitMode == .automatic {
            applyFitMode()
        }
    }

    func windowWillClose(_ notification: Notification) {
        pdfView.document = nil
        onClose?(self)
    }

    @objc func showFind(_ sender: Any?) {
        findBar.isHidden = false
        window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
        updateFindResults()
    }

    @objc func hideFind(_ sender: Any?) {
        findBar.isHidden = true
        searchField.stringValue = ""
        clearSearch()
        window?.makeFirstResponder(pdfView)
    }

    @objc func findNext(_ sender: Any?) {
        guard !searchResults.isEmpty else {
            showFind(sender)
            return
        }

        searchIndex = (searchIndex + 1) % searchResults.count
        showSearchResult()
    }

    @objc func findPrevious(_ sender: Any?) {
        guard !searchResults.isEmpty else {
            showFind(sender)
            return
        }

        searchIndex = (searchIndex - 1 + searchResults.count) % searchResults.count
        showSearchResult()
    }

    @objc func toggleSidebar(_ sender: Any?) {
        sidebarVisible.toggle()
        thumbnailScrollView.isHidden = !sidebarVisible
        applyFitMode()
    }

    @objc func goToFirstPage(_ sender: Any?) {
        pdfView.goToFirstPage(sender)
        updateStatus()
    }

    @objc func goToPreviousPage(_ sender: Any?) {
        pdfView.goToPreviousPage(sender)
        updateStatus()
    }

    @objc func goToNextPage(_ sender: Any?) {
        pdfView.goToNextPage(sender)
        updateStatus()
    }

    @objc func goToLastPage(_ sender: Any?) {
        pdfView.goToLastPage(sender)
        updateStatus()
    }

    @objc func goToPageFromField(_ sender: Any?) {
        let requestedPage = max(1, min(pdfDocument.pageCount, Int(pageField.stringValue) ?? 1))
        guard let page = pdfDocument.page(at: requestedPage - 1) else { return }

        pdfView.go(to: page)
        updateStatus()
        window?.makeFirstResponder(pdfView)
    }

    @objc func goToPagePrompt(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Enter a page number from 1 to \(pdfDocument.pageCount)."
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(string: pageField.stringValue)
        field.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
        alert.accessoryView = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let requestedPage = max(1, min(pdfDocument.pageCount, Int(field.stringValue) ?? 1))
        guard let page = pdfDocument.page(at: requestedPage - 1) else { return }

        pdfView.go(to: page)
        updateStatus()
    }

    @objc func zoomIn(_ sender: Any?) {
        fitMode = .none
        pdfView.zoomIn(sender)
        updateStatus()
    }

    @objc func zoomOut(_ sender: Any?) {
        fitMode = .none
        pdfView.zoomOut(sender)
        updateStatus()
    }

    @objc func actualSize(_ sender: Any?) {
        fitMode = .none
        pdfView.autoScales = false
        pdfView.scaleFactor = 1.0
        updateStatus()
    }

    @objc func fitPage(_ sender: Any?) {
        fitMode = .page
        pdfView.autoScales = true
        updateStatus()
    }

    @objc func fitWidth(_ sender: Any?) {
        fitMode = .width
        pdfView.autoScales = false
        guard let page = pdfView.currentPage ?? pdfDocument.page(at: 0) else {
            updateStatus()
            return
        }

        let bounds = page.bounds(for: pdfView.displayBox)
        let availableWidth = max(1, pdfView.bounds.width - 48)
        pdfView.scaleFactor = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, availableWidth / bounds.width))
        updateStatus()
    }

    @objc func rotateLeft(_ sender: Any?) {
        rotateCurrentPage(by: -90)
    }

    @objc func rotateRight(_ sender: Any?) {
        rotateCurrentPage(by: 90)
    }

    @objc func copySelection(_ sender: Any?) {
        pdfView.copy(sender)
    }

    @objc private func closeFindFromButton(_ sender: Any?) {
        hideFind(sender)
    }

    @objc private func previousMatchFromButton(_ sender: Any?) {
        findPrevious(sender)
    }

    @objc private func nextMatchFromButton(_ sender: Any?) {
        findNext(sender)
    }

    @objc private func navigationChanged(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            goToFirstPage(sender)
        case 1:
            goToPreviousPage(sender)
        case 2:
            goToNextPage(sender)
        case 3:
            goToLastPage(sender)
        default:
            break
        }
    }

    @objc private func zoomChanged(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            zoomOut(sender)
        case 1:
            actualSize(sender)
        case 2:
            zoomIn(sender)
        default:
            break
        }
    }

    @objc private func fitChanged(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            fitPage(sender)
        case 1:
            fitWidth(sender)
        default:
            break
        }
    }

    @objc private func rotateChanged(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            rotateLeft(sender)
        case 1:
            rotateRight(sender)
        default:
            break
        }
    }

    @objc private func pdfPageChanged(_ notification: Notification) {
        updateStatus()
    }

    @objc private func pdfScaleChanged(_ notification: Notification) {
        updateStatus()
    }

    private func configurePDFView() {
        pdfView.document = pdfDocument
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.minScaleFactor = 0.2
        pdfView.maxScaleFactor = 5.0
        pdfView.backgroundColor = NSColor(calibratedWhite: 0.94, alpha: 1.0)
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pdfView.setContentHuggingPriority(.defaultLow, for: .vertical)
    }

    private func configureContentView() {
        thumbnailView.pdfView = pdfView
        thumbnailView.thumbnailSize = NSSize(width: 92, height: 128)
        thumbnailView.backgroundColor = .controlBackgroundColor

        thumbnailScrollView.documentView = thumbnailView
        thumbnailScrollView.hasVerticalScroller = true
        thumbnailScrollView.autohidesScrollers = true
        thumbnailScrollView.drawsBackground = true
        thumbnailScrollView.backgroundColor = .controlBackgroundColor
        thumbnailScrollView.widthAnchor.constraint(equalToConstant: 152).isActive = true
        thumbnailScrollView.isHidden = true

        readerStack.orientation = .horizontal
        readerStack.alignment = .top
        readerStack.spacing = 0
        readerStack.addArrangedSubview(thumbnailScrollView)
        readerStack.addArrangedSubview(pdfView)

        configureFindBar()

        let rootStack = NSStackView(views: [findBar, readerStack])
        rootStack.orientation = .vertical
        rootStack.spacing = 0
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        let contentView = NSView()
        contentView.addSubview(rootStack)
        window?.contentView = contentView

        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor),
            rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    private func configureFindBar() {
        findBar.material = .headerView
        findBar.blendingMode = .withinWindow
        findBar.state = .active
        findBar.isHidden = true
        findBar.heightAnchor.constraint(equalToConstant: 42).isActive = true

        searchField.placeholderString = "Find"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: 260).isActive = true

        matchLabel.textColor = .secondaryLabelColor
        matchLabel.alignment = .right
        matchLabel.translatesAutoresizingMaskIntoConstraints = false
        matchLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true

        let previousButton = makeButton(title: "", symbolName: "chevron.up", fallback: "Up", action: #selector(previousMatchFromButton(_:)))
        previousButton.toolTip = "Previous Match"

        let nextButton = makeButton(title: "", symbolName: "chevron.down", fallback: "Down", action: #selector(nextMatchFromButton(_:)))
        nextButton.toolTip = "Next Match"

        let closeButton = makeButton(title: "", symbolName: "xmark", fallback: "Close", action: #selector(closeFindFromButton(_:)))
        closeButton.toolTip = "Close Find"

        let stack = NSStackView(views: [searchField, matchLabel, previousButton, nextButton, closeButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        findBar.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.trailingAnchor.constraint(equalTo: findBar.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: findBar.centerYAnchor)
        ])
    }

    private func configureToolbar() {
        let toolbar = NSToolbar(identifier: "PDFLight.toolbar")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconOnly
        toolbar.sizeMode = .small

        window?.toolbar = toolbar
        window?.toolbarStyle = .unifiedCompact
    }

    private func observePDFView() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pdfPageChanged(_:)),
            name: .PDFViewPageChanged,
            object: pdfView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pdfScaleChanged(_:)),
            name: .PDFViewScaleChanged,
            object: pdfView
        )
    }

    private func clearSearch() {
        pendingSearch?.cancel()
        searchResults = []
        searchIndex = -1
        matchLabel.stringValue = ""
        pdfView.highlightedSelections = nil
        pdfView.setCurrentSelection(nil, animate: false)
    }

    private func scheduleFindUpdate() {
        pendingSearch?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.updateFindResults()
        }
        pendingSearch = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: workItem)
    }

    private func updateFindResults() {
        pendingSearch?.cancel()

        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            clearSearch()
            return
        }

        let results = pdfDocument.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        searchResults = results
        searchIndex = results.isEmpty ? -1 : 0
        pdfView.highlightedSelections = results

        if results.isEmpty {
            matchLabel.stringValue = "0 / 0"
            pdfView.setCurrentSelection(nil, animate: false)
        } else {
            showSearchResult()
        }
    }

    private func showSearchResult() {
        guard searchResults.indices.contains(searchIndex) else { return }

        let selection = searchResults[searchIndex]
        pdfView.setCurrentSelection(selection, animate: true)
        pdfView.go(to: selection)
        matchLabel.stringValue = "\(searchIndex + 1) / \(searchResults.count)"
        updateStatus()
    }

    private func applyFitMode() {
        switch fitMode {
        case .automatic, .page:
            pdfView.autoScales = true
        case .width:
            fitWidth(nil)
        case .none:
            break
        }
    }

    private func rotateCurrentPage(by degrees: Int) {
        guard let page = pdfView.currentPage else { return }

        let nextRotation = ((page.rotation + degrees) % 360 + 360) % 360
        page.rotation = nextRotation
        pdfView.layoutDocumentView()
        applyFitMode()
        updateStatus()
    }

    private func updateStatus() {
        let currentPageNumber: Int
        if let currentPage = pdfView.currentPage {
            currentPageNumber = max(1, pdfDocument.index(for: currentPage) + 1)
        } else {
            currentPageNumber = min(1, pdfDocument.pageCount)
        }

        pageField.stringValue = "\(currentPageNumber)"
        pageCountLabel.stringValue = "/ \(pdfDocument.pageCount)"
        zoomLabel.stringValue = "\(Int(round(pdfView.scaleFactor * 100)))%"
    }

    private func makeButton(title: String, symbolName: String, fallback: String, action: Selector) -> NSButton {
        let button = NSButton(title: title.isEmpty ? fallback : title, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.setButtonType(.momentaryPushIn)
        button.controlSize = .small
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 28).isActive = true

        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: fallback) {
            button.image = image
            button.title = title
            button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }

        return button
    }

    private func toolbarItem(_ identifier: NSToolbarItem.Identifier, label: String, view: NSView) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.paletteLabel = label
        item.toolTip = label
        item.view = view
        return item
    }

    private func toolbarSegment(labels: [String], action: Selector) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: labels, trackingMode: .momentary, target: self, action: action)
        control.controlSize = .small
        control.segmentStyle = .texturedRounded
        return control
    }
}

extension PDFWindowController: NSToolbarDelegate {
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .pdfLightSidebar,
            .pdfLightNavigation,
            .pdfLightPage,
            .pdfLightFind,
            .pdfLightZoom,
            .pdfLightFit,
            .pdfLightRotate,
            .space,
            .flexibleSpace
        ]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .pdfLightSidebar,
            .space,
            .pdfLightNavigation,
            .pdfLightPage,
            .flexibleSpace,
            .pdfLightFind,
            .space,
            .pdfLightZoom,
            .pdfLightFit,
            .pdfLightRotate
        ]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier {
        case .pdfLightSidebar:
            let button = makeButton(title: "", symbolName: "sidebar.left", fallback: "Sidebar", action: #selector(toggleSidebar(_:)))
            button.toolTip = "Toggle Sidebar"
            return toolbarItem(itemIdentifier, label: "Sidebar", view: button)

        case .pdfLightNavigation:
            let control = toolbarSegment(labels: ["|<", "<", ">", ">|"], action: #selector(navigationChanged(_:)))
            control.toolTip = "Page Navigation"
            return toolbarItem(itemIdentifier, label: "Navigate", view: control)

        case .pdfLightPage:
            pageField.alignment = .right
            pageField.target = self
            pageField.action = #selector(goToPageFromField(_:))
            pageField.controlSize = .small
            pageField.translatesAutoresizingMaskIntoConstraints = false
            pageField.widthAnchor.constraint(equalToConstant: 44).isActive = true

            pageCountLabel.textColor = .secondaryLabelColor
            pageCountLabel.controlSize = .small

            let stack = NSStackView(views: [NSTextField(labelWithString: "Page"), pageField, pageCountLabel])
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = 5
            return toolbarItem(itemIdentifier, label: "Page", view: stack)

        case .pdfLightFind:
            let button = makeButton(title: "", symbolName: "magnifyingglass", fallback: "Find", action: #selector(showFind(_:)))
            button.toolTip = "Find"
            return toolbarItem(itemIdentifier, label: "Find", view: button)

        case .pdfLightZoom:
            zoomLabel.alignment = .center
            zoomLabel.textColor = .secondaryLabelColor
            zoomLabel.controlSize = .small
            zoomLabel.translatesAutoresizingMaskIntoConstraints = false
            zoomLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true

            let control = toolbarSegment(labels: ["-", "1:1", "+"], action: #selector(zoomChanged(_:)))
            control.toolTip = "Zoom"

            let stack = NSStackView(views: [control, zoomLabel])
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = 6
            return toolbarItem(itemIdentifier, label: "Zoom", view: stack)

        case .pdfLightFit:
            let control = toolbarSegment(labels: ["Fit", "Width"], action: #selector(fitChanged(_:)))
            control.toolTip = "Fit Page or Width"
            return toolbarItem(itemIdentifier, label: "Fit", view: control)

        case .pdfLightRotate:
            let control = toolbarSegment(labels: ["Rot L", "Rot R"], action: #selector(rotateChanged(_:)))
            control.toolTip = "Rotate Current Page"
            return toolbarItem(itemIdentifier, label: "Rotate", view: control)

        default:
            return nil
        }
    }
}

extension PDFWindowController: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard notification.object as? NSSearchField === searchField else { return }
        scheduleFindUpdate()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === searchField else { return false }

        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            findNext(control)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            findPrevious(control)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            hideFind(control)
            return true
        default:
            return false
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var windows: [PDFWindowController] = []
    private var receivedOpenEvent = false
    private var keyMonitor: Any?

    private var activeController: PDFWindowController? {
        if let keyWindow = NSApp.keyWindow,
           let controller = windows.first(where: { $0.window === keyWindow }) {
            return controller
        }

        return windows.last
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = makeMainMenu()
        installKeyboardMonitor()
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.receivedOpenEvent else { return }
            self.showOpenPanel()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        receivedOpenEvent = true

        var openedAnyFile = false
        for filename in filenames {
            if openPDF(at: URL(fileURLWithPath: filename)) {
                openedAnyFile = true
            }
        }

        sender.reply(toOpenOrPrint: openedAnyFile ? .success : .failure)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(openDocument(_:)) ||
            menuItem.action == #selector(NSApplication.terminate(_:)) {
            return true
        }

        return activeController != nil
    }

    @objc private func openDocument(_ sender: Any?) {
        showOpenPanel()
    }

    @objc private func printDocument(_ sender: Any?) {
        guard let pdfView = activeController?.window?.contentView?.descendantPDFView() else { return }
        pdfView.print(with: NSPrintInfo.shared, autoRotate: true)
    }

    @objc private func copySelection(_ sender: Any?) {
        activeController?.copySelection(sender)
    }

    @objc private func showFind(_ sender: Any?) {
        activeController?.showFind(sender)
    }

    @objc private func findNext(_ sender: Any?) {
        activeController?.findNext(sender)
    }

    @objc private func findPrevious(_ sender: Any?) {
        activeController?.findPrevious(sender)
    }

    @objc private func hideFind(_ sender: Any?) {
        activeController?.hideFind(sender)
    }

    @objc private func toggleSidebar(_ sender: Any?) {
        activeController?.toggleSidebar(sender)
    }

    @objc private func goToFirstPage(_ sender: Any?) {
        activeController?.goToFirstPage(sender)
    }

    @objc private func goToPreviousPage(_ sender: Any?) {
        activeController?.goToPreviousPage(sender)
    }

    @objc private func goToNextPage(_ sender: Any?) {
        activeController?.goToNextPage(sender)
    }

    @objc private func goToLastPage(_ sender: Any?) {
        activeController?.goToLastPage(sender)
    }

    @objc private func goToPagePrompt(_ sender: Any?) {
        activeController?.goToPagePrompt(sender)
    }

    @objc private func zoomIn(_ sender: Any?) {
        activeController?.zoomIn(sender)
    }

    @objc private func zoomOut(_ sender: Any?) {
        activeController?.zoomOut(sender)
    }

    @objc private func actualSize(_ sender: Any?) {
        activeController?.actualSize(sender)
    }

    @objc private func fitPage(_ sender: Any?) {
        activeController?.fitPage(sender)
    }

    @objc private func fitWidth(_ sender: Any?) {
        activeController?.fitWidth(sender)
    }

    @objc private func rotateLeft(_ sender: Any?) {
        activeController?.rotateLeft(sender)
    }

    @objc private func rotateRight(_ sender: Any?) {
        activeController?.rotateRight(sender)
    }

    private func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        panel.begin { [weak self] response in
            guard let self else { return }
            guard response == .OK else {
                if self.windows.isEmpty {
                    NSApp.terminate(nil)
                }
                return
            }

            for url in panel.urls {
                _ = self.openPDF(at: url)
            }
        }
    }

    @discardableResult
    private func openPDF(at url: URL) -> Bool {
        guard let document = PDFDocument(url: url) else {
            presentOpenError(for: url)
            return false
        }

        let controller = PDFWindowController(url: url, document: document)
        controller.onClose = { [weak self, weak controller] _ in
            guard let self, let controller else { return }
            self.windows.removeAll { $0 === controller }
        }

        windows.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        return true
    }

    private func presentOpenError(for url: URL) {
        let alert = NSAlert()
        alert.messageText = "Could not open PDF"
        alert.informativeText = url.path
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func installKeyboardMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = event.charactersIgnoringModifiers?.lowercased()

            if key == "f" && flags.contains(.control) {
                self.activeController?.showFind(event)
                return nil
            }

            if event.keyCode == 53, self.activeController?.isFindVisible == true {
                self.activeController?.hideFind(event)
                return nil
            }

            return event
        }
    }

    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)

        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

        let openItem = NSMenuItem(title: "Open...", action: #selector(openDocument(_:)), keyEquivalent: "o")
        openItem.target = self
        fileMenu.addItem(openItem)
        fileMenu.addItem(NSMenuItem.separator())

        let closeItem = NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(closeItem)

        let printItem = NSMenuItem(title: "Print...", action: #selector(printDocument(_:)), keyEquivalent: "p")
        printItem.target = self
        fileMenu.addItem(printItem)

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)

        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu

        let copyItem = NSMenuItem(title: "Copy", action: #selector(copySelection(_:)), keyEquivalent: "c")
        copyItem.target = self
        editMenu.addItem(copyItem)
        editMenu.addItem(NSMenuItem.separator())

        let findItem = NSMenuItem(title: "Find...", action: #selector(showFind(_:)), keyEquivalent: "f")
        findItem.target = self
        editMenu.addItem(findItem)

        let findNextItem = NSMenuItem(title: "Find Next", action: #selector(findNext(_:)), keyEquivalent: "g")
        findNextItem.target = self
        editMenu.addItem(findNextItem)

        let findPreviousItem = NSMenuItem(title: "Find Previous", action: #selector(findPrevious(_:)), keyEquivalent: "g")
        findPreviousItem.keyEquivalentModifierMask = [.command, .shift]
        findPreviousItem.target = self
        editMenu.addItem(findPreviousItem)

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)

        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu

        addMenuItem("Toggle Sidebar", action: #selector(toggleSidebar(_:)), key: "s", modifiers: [.command, .option], to: viewMenu)
        viewMenu.addItem(NSMenuItem.separator())
        addMenuItem("Zoom In", action: #selector(zoomIn(_:)), key: "=", to: viewMenu)
        addMenuItem("Zoom Out", action: #selector(zoomOut(_:)), key: "-", to: viewMenu)
        addMenuItem("Actual Size", action: #selector(actualSize(_:)), key: "0", to: viewMenu)
        addMenuItem("Fit Page", action: #selector(fitPage(_:)), key: "9", to: viewMenu)
        addMenuItem("Fit Width", action: #selector(fitWidth(_:)), key: "8", to: viewMenu)
        viewMenu.addItem(NSMenuItem.separator())
        addMenuItem("Rotate Left", action: #selector(rotateLeft(_:)), key: "l", modifiers: [.command, .option], to: viewMenu)
        addMenuItem("Rotate Right", action: #selector(rotateRight(_:)), key: "r", modifiers: [.command, .option], to: viewMenu)

        let goMenuItem = NSMenuItem()
        mainMenu.addItem(goMenuItem)

        let goMenu = NSMenu(title: "Go")
        goMenuItem.submenu = goMenu

        addMenuItem("First Page", action: #selector(goToFirstPage(_:)), key: "\u{F729}", to: goMenu)
        addMenuItem("Previous Page", action: #selector(goToPreviousPage(_:)), key: "\u{F72E}", to: goMenu)
        addMenuItem("Next Page", action: #selector(goToNextPage(_:)), key: "\u{F72D}", to: goMenu)
        addMenuItem("Last Page", action: #selector(goToLastPage(_:)), key: "\u{F72B}", to: goMenu)
        goMenu.addItem(NSMenuItem.separator())
        addMenuItem("Go to Page...", action: #selector(goToPagePrompt(_:)), key: "g", modifiers: [.command, .option], to: goMenu)

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        NSApp.windowsMenu = windowMenu

        return mainMenu
    }

    private func addMenuItem(
        _ title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = [.command],
        to menu: NSMenu
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        menu.addItem(item)
    }
}

private extension NSView {
    func descendantPDFView() -> PDFView? {
        if let pdfView = self as? PDFView {
            return pdfView
        }

        for subview in subviews {
            if let pdfView = subview.descendantPDFView() {
                return pdfView
            }
        }

        return nil
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
