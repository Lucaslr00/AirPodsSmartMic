import AppKit
import SwiftUI

struct HUDCapsuleView: View {
    let title: String
    let subtitle: String
    let symbolName: String
    let accentColor: Color

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.2))
                    .frame(width: 38, height: 38)
                Image(systemName: symbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 320, height: 60)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.96), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1.0)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
    }
}

final class HUDWindow {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?

    func show(title: String, subtitle: String, symbolName: String, accentColor: Color) {
        DispatchQueue.main.async { [weak self] in
            self?.present(title: title, subtitle: subtitle, symbolName: symbolName, accentColor: accentColor)
        }
    }

    private func present(title: String, subtitle: String, symbolName: String, accentColor: Color) {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)

        let width: CGFloat = 320
        let height: CGFloat = 60
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let originX = screenFrame.midX - width / 2
        let originY = screenFrame.minY + 92

        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]

        let hosting = NSHostingView(rootView: HUDCapsuleView(
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            accentColor: accentColor
        ))
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        panel.contentView = hosting

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }

        self.panel = panel

        let workItem = DispatchWorkItem { [weak self] in
            guard let activePanel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                activePanel.animator().alphaValue = 0
            }, completionHandler: {
                activePanel.orderOut(nil)
            })
        }
        hideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: workItem)
    }
}
