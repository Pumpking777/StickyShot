import Cocoa
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var statusItem: NSStatusItem!
    var query: NSMetadataQuery!
    var stickyWindows: [NSWindow] = []
    let appStartTime = Date()

    var autoStartMenuItem: NSMenuItem!

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        // Setup Menu Bar Item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "📸"
        }
        
        let menu = NSMenu()
        
        // Auto Start Menu Item
        autoStartMenuItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleAutoStart), keyEquivalent: "")
        updateAutoStartMenuState()
        menu.addItem(autoStartMenuItem)
        menu.addItem(NSMenuItem.separator())
        
        menu.addItem(NSMenuItem(title: "Quit StickyShot", action: #selector(quitApp), keyEquivalent: "q"))
        statusItem.menu = menu

        // Start monitoring for screenshots
        startMonitoring()
    }

    @objc func toggleAutoStart() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            updateAutoStartMenuState()
        } catch {
            print("Failed to toggle auto start: \(error)")
        }
    }
    
    func updateAutoStartMenuState() {
        if SMAppService.mainApp.status == .enabled {
            autoStartMenuItem.state = .on
        } else {
            autoStartMenuItem.state = .off
        }
    }

    var timer: Timer?
    var processedFiles: Set<String> = []

    func startMonitoring() {
        print("Started polling Desktop for screenshots after: \(appStartTime)")
        
        timer = Timer.scheduledTimer(timeInterval: 1.0, target: self, selector: #selector(pollDesktop), userInfo: nil, repeats: true)
        RunLoop.current.add(timer!, forMode: .common)
    }

    @objc func pollDesktop() {
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        do {
            let files = try FileManager.default.contentsOfDirectory(at: desktopURL, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)
            
            for file in files {
                // Check if it's a screenshot by name (English or Japanese)
                let name = file.lastPathComponent
                if name.hasPrefix("Screenshot") || name.hasPrefix("スクリーンショット") {
                    
                    // Check creation date
                    if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                       let creationDate = attrs[.creationDate] as? Date {
                        
                        // If created after app started
                        if creationDate >= appStartTime {
                            let path = file.path
                            
                            // Check if we already processed this file
                            if !processedFiles.contains(path) {
                                processedFiles.insert(path)
                                print("Detected screenshot via polling: \(path)")
                                showSticky(for: path)
                            }
                        }
                    }
                }
            }
        } catch {
            print("Error reading desktop: \(error)")
        }
    }

    func showSticky(for path: String) {
        guard let image = NSImage(contentsOfFile: path) else { return }
        
        // Calculate window size (max width/height 300)
        let maxSize: CGFloat = 300
        var size = image.size
        let ratio = size.width / size.height
        if size.width > maxSize || size.height > maxSize {
            if ratio > 1 {
                size.width = maxSize
                size.height = maxSize / ratio
            } else {
                size.height = maxSize
                size.width = maxSize * ratio
            }
        }
        
        // Position at bottom right
        let screenRect = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        let offset: CGFloat = 20 + CGFloat(stickyWindows.count * 20) // offset multiple windows slightly
        let windowRect = NSRect(x: screenRect.maxX - size.width - offset,
                                y: screenRect.minY + offset,
                                width: size.width,
                                height: size.height)
        
        let window = NSPanel(contentRect: windowRect,
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered,
                             defer: false)
        
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating // Always on top
        window.delegate = self
        
        let draggableView = DraggableView(frame: NSRect(origin: .zero, size: size))
        draggableView.imagePath = path
        draggableView.image = image
        draggableView.onClose = { [weak self, weak window] in
            guard let self = self, let win = window else { return }
            win.close()
            if let idx = self.stickyWindows.firstIndex(of: win) {
                self.stickyWindows.remove(at: idx)
            }
        }
        
        window.contentView = draggableView
        window.orderFront(nil)
        stickyWindows.append(window)
    }

    @objc func quitApp() {
        NSApplication.shared.terminate(self)
    }
}

class DraggableView: NSView, NSDraggingSource {
    var imagePath: String?
    var image: NSImage?
    var onClose: (() -> Void)?
    
    private var closeButton: NSButton!
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    func setup() {
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.layer?.masksToBounds = true
        self.layer?.borderWidth = 1
        self.layer?.borderColor = NSColor.lightGray.withAlphaComponent(0.5).cgColor
        
        // Add close button
        closeButton = NSButton(title: "✕", target: self, action: #selector(closeClicked))
        closeButton.isBordered = false
        closeButton.bezelStyle = .inline
        closeButton.contentTintColor = .white
        closeButton.font = NSFont.systemFont(ofSize: 14, weight: .bold)
        
        // Add a dark circular background to the close button for visibility
        let btnLayer = CALayer()
        btnLayer.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
        btnLayer.cornerRadius = 10
        closeButton.wantsLayer = true
        closeButton.layer = btnLayer
        
        self.addSubview(closeButton)
        closeButton.isHidden = true
    }
    
    private var trackingArea: NSTrackingArea?
    
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea {
            self.removeTrackingArea(ta)
        }
        let ta = NSTrackingArea(rect: self.bounds,
                                options: [.mouseEnteredAndExited, .activeAlways],
                                owner: self,
                                userInfo: nil)
        self.addTrackingArea(ta)
        self.trackingArea = ta
    }
    
    override func layout() {
        super.layout()
        closeButton.frame = NSRect(x: self.bounds.width - 24, y: self.bounds.height - 24, width: 20, height: 20)
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        image?.draw(in: self.bounds)
    }
    
    @objc func closeClicked() {
        onClose?()
    }
    
    // Hover effects for close button
    override func mouseEntered(with event: NSEvent) {
        closeButton.isHidden = false
    }
    
    override func mouseExited(with event: NSEvent) {
        closeButton.isHidden = true
    }
    
    // MARK: - Dragging
    
    override func mouseDown(with event: NSEvent) {
        guard let path = imagePath else { return }
        let url = URL(fileURLWithPath: path)
        
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(self.bounds, contents: image)
        
        let session = self.beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }
    
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .copy
    }
    
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // If the operation was not empty, it means it was dropped successfully
        if !operation.isEmpty {
            onClose?()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
