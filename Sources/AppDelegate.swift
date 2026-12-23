import AppKit
import Carbon
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let audioManager = AudioManager()
    private let rssiMonitor = BluetoothRSSIMonitor()
    private lazy var controller = SmartSwitchController(audioManager: audioManager, rssiMonitor: rssiMonitor)
    private var hotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.action = #selector(togglePopover)
            button.target = self
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hostingController = NSHostingController(
            rootView: PopoverRootView(controller: controller) {
                NSApplication.shared.terminate(nil)
            }
        )
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController
        popover.contentSize = NSSize(width: 340, height: 430)

        controller.onIconNeedsUpdate = { [weak self] in
            self?.updateStatusIcon()
        }
        controller.start()
        registerGlobalHotKey()
        updateStatusIcon()
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            if let hosting = popover.contentViewController {
                let fitting = hosting.view.fittingSize
                let maxH = (NSScreen.main?.visibleFrame.height ?? 700) - 80
                popover.contentSize = NSSize(
                    width: max(340, fitting.width),
                    height: min(max(320, fitting.height), maxH)
                )
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func registerGlobalHotKey() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                delegate.controller.toggleQuickMode()
            }
            return noErr
        }, 1, &eventSpec, selfPtr, nil)

        let hotKeyID = EventHotKeyID(signature: OSType(0x4150534D), id: 1) // 'APSM'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_A),
            UInt32(optionKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let symbolName: String
        if controller.connectedAirPods == nil {
            symbolName = "airpods"
        } else if controller.activeState == .walk {
            symbolName = "figure.walk"
        } else {
            symbolName = "airpods.gen4"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "AirPodsSmartMic")
            ?? NSImage(systemSymbolName: "airpods", accessibilityDescription: "AirPodsSmartMic")
        image?.isTemplate = true
        button.image = image
    }
}
