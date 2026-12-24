import SwiftUI

enum PopoverTab: String, CaseIterable {
    case dashboard
    case rules
    case health

    var title: String {
        switch self {
        case .dashboard: return L10n.t("Painel", "Dashboard")
        case .rules: return L10n.t("Regras", "Rules")
        case .health: return L10n.t("Saude", "Health")
        }
    }
}

struct PopoverRootView: View {
    @ObservedObject var controller: SmartSwitchController
    let onQuit: () -> Void

    private var isConnected: Bool { controller.connectedAirPods != nil }
    private var isWalk: Bool { controller.activeState == .walk && isConnected }
    private var accentColor: Color {
        if !isConnected { return .gray }
        return isWalk ? .orange : Color(red: 0.04, green: 0.52, blue: 1.0)
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $controller.selectedTab) {
                ForEach(PopoverTab.allCases, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch controller.selectedTab {
                case .dashboard:
                    dashboardTab
                case .rules:
                    rulesTab
                case .health:
                    healthTab
                }
            }

            footerBar
        }
        .padding(12)
        .frame(width: 340)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Tab 1: Dashboard

    private var dashboardTab: some View {
        VStack(spacing: 11) {
            headerCard
            if isConnected && controller.currentListeningMode != nil {
                listeningModeCard
            }
            signalCard
            modeSelector
        }
    }

    private var headerCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.32), accentColor.opacity(0.12)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 46, height: 46)
                        .overlay(
                            Circle()
                                .strokeBorder(accentColor.opacity(0.45), lineWidth: 1)
                        )

                    Image(systemName: isWalk ? "figure.walk" : "airpods.gen4")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(accentColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(controller.connectedAirPods?.name ?? L10n.t("AirPods desconectados", "AirPods disconnected"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)

                        if controller.isCallActive {
                            Text(L10n.t("Em chamada", "In Call"))
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.2), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 7, height: 7)
                        Text(statusSubtitle)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }

            if isConnected, let m = controller.latestMetrics,
               (m.leftBattery != nil || m.rightBattery != nil || m.caseBattery != nil) {
                HStack(spacing: 8) {
                    if let l = m.leftBattery { BatteryPill(label: "E", valueText: l) }
                    if let r = m.rightBattery { BatteryPill(label: "D", valueText: r) }
                    if let c = m.caseBattery { BatteryPill(label: L10n.t("Estojo", "Case"), valueText: c) }
                }
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
        )
    }

    private var statusSubtitle: String {
        guard isConnected else { return L10n.t("Conecte os AirPods na saida", "Connect AirPods as output") }
        return isWalk
            ? L10n.t("Mic AirPods ativo (HFP)", "AirPods Mic active (HFP)")
            : L10n.t("Audio Limpo (A2DP + Mic Mac)", "Clean Audio (A2DP + Mac Mic)")
    }

    private var listeningModeCard: some View {
        HStack(spacing: 6) {
            ForEach(ListeningMode.allCases) { mode in
                let isSelected = controller.currentListeningMode == mode
                Button {
                    controller.setListeningMode(mode)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(mode.title)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        isSelected ? accentColor.opacity(0.22) : Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .foregroundStyle(isSelected ? accentColor : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
        )
    }

    private var signalCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L10n.t("Sinal Bluetooth", "Bluetooth Signal"), systemImage: "dot.radiowaves.left.and.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if let rssi = controller.smoothedRSSI ?? controller.latestMetrics?.rssi {
                    Text("\(rssi) dBm")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accentColor)
                } else {
                    Text(L10n.t("Aguardando...", "Waiting..."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            SignalMeterBar(
                rssi: controller.smoothedRSSI ?? controller.latestMetrics?.rssi,
                threshold: controller.walkThreshold,
                accentColor: accentColor
            )
            .frame(height: 12)

            HStack {
                Text(L10n.t("Troca em \(controller.walkThreshold) dBm", "Switch at \(controller.walkThreshold) dBm"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    controller.calibrateAtDesk()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: controller.justCalibrated ? "checkmark.circle.fill" : "scope")
                        Text(controller.justCalibrated ? L10n.t("Calibrado!", "Calibrated!") : L10n.t("Calibrar Mesa", "Calibrate Desk"))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        (controller.justCalibrated ? Color.green : accentColor).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(controller.justCalibrated ? .green : accentColor)
                }
                .buttonStyle(.plain)
                .disabled(!isConnected)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
        )
    }

    private var modeSelector: some View {
        HStack(spacing: 8) {
            ForEach(OperationMode.allCases, id: \.self) { mode in
                let isSelected = controller.operationMode == mode
                let cardColor: Color = mode == .walk ? .orange : Color(red: 0.04, green: 0.52, blue: 1.0)

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        controller.setOperationMode(mode)
                    }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 15, weight: .semibold))
                        Text(mode.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        isSelected ? cardColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? cardColor.opacity(0.7) : Color.primary.opacity(0.14), lineWidth: 1)
                    )
                    .foregroundStyle(isSelected ? cardColor : .primary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 2: Rules

    private var rulesTab: some View {
        VStack(spacing: 11) {
            VStack(spacing: 10) {
                Toggle(L10n.t("Trocar por distancia so em chamadas", "Auto-switch only during calls"), isOn: $controller.switchOnlyDuringCalls)
                    .font(.system(size: 11.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(L10n.t("Sensibilidade da Distancia", "Distance Sensitivity"))
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Text("\(controller.walkThreshold) dBm")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Slider(
                        value: Binding(
                            get: { Double(controller.walkThreshold) },
                            set: { controller.setWalkThreshold(Int($0.rounded())) }
                        ),
                        in: -85...(-55),
                        step: 1
                    )
                    .controlSize(.small)
                }

                HStack {
                    Text(L10n.t("Mic da Mesa", "Desk Mic"))
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { controller.preferredDeskMicUID ?? "" },
                        set: { controller.selectDeskMic(uid: $0) }
                    )) {
                        ForEach(controller.deskMicCandidatesList) { mic in
                            Text(mic.name).tag(mic.uid)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 185)
                }
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
            )

            VStack(spacing: 9) {
                HStack {
                    Text(L10n.t("Ao entrar em chamada", "On call start"))
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Picker("", selection: $controller.callStartRule) {
                        ForEach(CallListeningRule.allCases) { rule in
                            Text(rule.title).tag(rule)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 155)
                }

                HStack {
                    Text(L10n.t("Ao sair da chamada", "On call end"))
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Picker("", selection: $controller.callEndRule) {
                        ForEach(CallListeningRule.allCases) { rule in
                            Text(rule.title).tag(rule)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 155)
                }

                Divider().opacity(0.4)

                HStack {
                    Toggle(L10n.t("Avisos sonoros estilo AirPods", "AirPods-style sound chimes"), isOn: $controller.soundsEnabled)
                        .font(.system(size: 11.5, weight: .medium))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    Spacer()
                    Button(L10n.t("Mutar", "Mute")) {
                        controller.previewSound(.mute)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button(L10n.t("Desmutar", "Unmute")) {
                        controller.previewSound(.unmute)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Toggle(L10n.t("Iniciar com o macOS", "Launch at login"), isOn: Binding(
                    get: { controller.launchAtLoginEnabled },
                    set: { controller.setLaunchAtLogin($0) }
                ))
                .font(.system(size: 11.5, weight: .medium))
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
            )
        }
    }

    // MARK: - Tab 3: Health & Motion

    private var healthTab: some View {
        VStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(L10n.t("Historico de Bateria (24h)", "Battery History (24h)"), systemImage: "battery.100")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(controller.batterySamples.count) pts")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                BatteryHistoryChart(samples: controller.batterySamples)
                    .frame(height: 68)
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
            )

            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label(L10n.t("Sensores de Movimento", "Motion Sensors"), systemImage: "gyroscope")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if controller.isMotionAvailable {
                        Text("\(Int(controller.currentPitchDegrees.rounded()))°")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.t("Indisponivel", "Unavailable"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(L10n.t("Alerta de postura (cabeca baixa)", "Posture alert (head tilted down)"), isOn: $controller.postureAlertEnabled)
                    .font(.system(size: 11.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(!controller.isMotionAvailable)

                if controller.postureAlertEnabled {
                    HStack {
                        Text(L10n.t("Avisar apos", "Alert after"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: $controller.postureDurationSeconds) {
                            Text("15s").tag(15)
                            Text("30s").tag(30)
                            Text("60s").tag(60)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 140)
                    }
                }

                Divider().opacity(0.4)

                Toggle(L10n.t("Gestos de cabeca em chamadas", "Head gestures in calls"), isOn: $controller.headGesturesEnabled)
                    .font(.system(size: 11.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(!controller.isMotionAvailable)

                Text(L10n.t("Acenar (Sim): alterna modo  |  Balançar (Nao): muta mic", "Nod (Yes): switch mode  |  Shake (No): mute mic"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
            )
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Button {
                controller.toggleQuickMode()
            } label: {
                HStack(spacing: 5) {
                    Text(L10n.t("Alternar rapido", "Quick toggle"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("⌥ ⇧ A")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button(L10n.t("Sair", "Quit")) {
                onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

struct BatteryHistoryChart: View {
    let samples: [BatterySample]

    var body: some View {
        GeometryReader { geo in
            if samples.count < 2 {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.04))
                    Text(L10n.t("Coletando amostras de bateria...", "Collecting battery samples..."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.04))
                    chartPath(values: samples.map { $0.left }, size: geo.size)
                        .stroke(Color.cyan, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    chartPath(values: samples.map { $0.right }, size: geo.size)
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func chartPath(values: [Int?], size: CGSize) -> Path {
        var path = Path()
        let count = max(1, values.count - 1)
        var started = false
        for (idx, val) in values.enumerated() {
            guard let v = val else { continue }
            let x = size.width * CGFloat(idx) / CGFloat(count)
            let y = size.height * (1.0 - CGFloat(min(100, max(0, v))) / 100.0)
            if !started {
                path.move(to: CGPoint(x: x, y: y))
                started = true
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

struct BatteryPill: View {
    let label: String
    let valueText: String

    private var percentage: Double {
        let digits = valueText.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        return min(100, max(0, Double(digits) ?? 0)) / 100.0
    }

    private var barColor: Color {
        if percentage <= 0.2 { return .red }
        if percentage <= 0.4 { return .yellow }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(4, geo.size.width * percentage))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SignalMeterBar: View {
    let rssi: Int?
    let threshold: Int
    let accentColor: Color

    private func normalized(_ val: Int) -> Double {
        let clamped = min(-40, max(-90, val))
        return Double(clamped + 90) / 50.0
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let threshX = w * normalized(threshold)
            let fillW = rssi.map { w * normalized($0) } ?? 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                    .frame(height: 7)

                if rssi != nil {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.6), accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, fillW), height: 7)
                        .animation(.easeOut(duration: 0.3), value: fillW)
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 2, height: 12)
                    .offset(x: threshX - 1)
            }
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
