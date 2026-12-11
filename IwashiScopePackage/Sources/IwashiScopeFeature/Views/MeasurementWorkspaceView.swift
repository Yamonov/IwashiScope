import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum MeasurementSidebarTab: String, Codable, Hashable, Sendable {
    case measurementValues
    case spotreadLog
}

enum MeasurementSidebarTabSelectionPolicy {
    static func initialTab(
        for phase: MeasurementSessionPhase
    ) -> MeasurementSidebarTab? {
        guard phase != .workspace else { return nil }
        return phase == .launching ? .spotreadLog : .measurementValues
    }

    static func transitionTab(
        from previousPhase: MeasurementSessionPhase,
        to phase: MeasurementSessionPhase
    ) -> MeasurementSidebarTab? {
        if phase == .launching {
            return .spotreadLog
        }
        if previousPhase == .launching {
            return .measurementValues
        }
        return nil
    }
}

struct MeasurementWorkspaceView: View {
    @AppStorage("namesMeasurementsAfterCapture") private var namesMeasurementsAfterCapture = false
    @State private var pendingNamingEntryID: MeasurementHistoryEntry.ID?
    @State private var measurementNameDraft = ""
    @State private var showsMeasurementNameDialog = false
    @State private var exportErrorMessage = ""
    @State private var showsExportError = false
    @State private var isExporting = false
    @State private var pendingHistoryDeletion: MeasurementHistoryDeletionRequest?
    @State private var showsHistoryDeletionConfirmation = false
    @State private var usesPracticalSpectrumRange = true
    @State private var comparisonDiagram = ReflectanceComparisonDiagram.chromaticity
    @State private var historyPanelWidth = MeasurementHistoryPanelLayout.initialWidth
    @State private var spectrumYAxisConfigurations =
        SpectrumYAxisConfiguration.initialByMeasurementMode

    let mode: MeasurementMode
    let session: MeasurementSession
    let historyStore: MeasurementHistoryStore
    let userIlluminantStore: UserIlluminantStore
    @Binding var selectedSidebarTab: MeasurementSidebarTab
    let onChangeMode: () -> Void
    let onConnectInstrument: () -> Void
    let onImportHistory: () -> Void
    let onExportHistory: () -> Void

    var body: some View {
        ZStack {
            workspaceContent
                .disabled(busyPresentation != nil)

            if let busyPresentation {
                InstrumentBusyOverlay(
                    presentation: busyPresentation,
                    canCancelConnection: session.canCancelConnection,
                    onCancelConnection: session.cancelConnection,
                    onForceRestart: session.forceRestart
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button(action: onChangeMode) {
                    Label("モード選択へ戻る", systemImage: "chevron.backward")
                }
                .keyboardShortcut(.cancelAction)
                .help("spotreadを終了してモード選択へ戻ります（Esc）")
            }
        }
        .alert("書き出せませんでした", isPresented: $showsExportError) {
            Button("OK") {}
        } message: {
            Text(exportErrorMessage)
        }
        .alert("測定後名前を付ける", isPresented: $showsMeasurementNameDialog) {
            TextField("名前", text: $measurementNameDraft)
            Button("キャンセル", role: .cancel) {
                pendingNamingEntryID = nil
            }
            Button("OK") {
                if let pendingNamingEntryID {
                    historyStore.setName(measurementNameDraft, for: pendingNamingEntryID)
                }
                pendingNamingEntryID = nil
            }
        }
        .alert(
            pendingHistoryDeletion?.confirmationTitle ?? String(localized: "選択履歴を削除しますか？"),
            isPresented: $showsHistoryDeletionConfirmation,
            presenting: pendingHistoryDeletion
        ) { request in
            Button("削除", role: .destructive) {
                historyStore.removeEntries(entryIDs: request.entryIDs, for: request.mode)
                pendingHistoryDeletion = nil
            }
            Button("キャンセル", role: .cancel) {
                pendingHistoryDeletion = nil
            }
        } message: { request in
            Text("対象の\(request.entryIDs.count)件の測定履歴を削除します。ユーザー定義光源に登録中の履歴は残ります。この操作は取り消せません。")
        }
        .onChange(of: session.phase, initial: true) { previousPhase, phase in
            let tab = previousPhase == phase
                ? MeasurementSidebarTabSelectionPolicy.initialTab(for: phase)
                : MeasurementSidebarTabSelectionPolicy.transitionTab(
                    from: previousPhase,
                    to: phase
                )
            if let tab {
                selectedSidebarTab = tab
            }
        }
        .onChange(of: session.lastSavedMeasurementEntryID) { _, entryID in
            guard namesMeasurementsAfterCapture,
                  let entryID,
                  historyStore.entry(for: entryID)?.measurement.mode == mode else { return }
            pendingNamingEntryID = entryID
            measurementNameDraft = ""
            showsMeasurementNameDialog = true
        }
    }

    private var comparesReflectanceHistory: Bool {
        mode == .reflectance && historyStore.selectedEntryIDs(for: mode).count > 1
    }

    private var workspaceContent: some View {
        let comparing = comparesReflectanceHistory
        let comparisonEntries = comparing ? selectedEntries : []
        return HStack(spacing: 0) {
            MeasurementHistorySidebar(
                mode: mode,
                deletableEntryCount: historyStore.deletableEntryCount(for: mode),
                historyEntryCount: historyStore.orderedEntries(for: mode).count,
                onDeleteAll: deleteAllHistoryForCurrentMode,
                onImportHistory: onImportHistory,
                onExportHistory: onExportHistory
            ) {
                measurementHistory
            }
            .id(mode)
            .frame(width: historyPanelWidth)
            .frame(maxHeight: .infinity)

            MeasurementHistoryPanelDivider(panelWidth: $historyPanelWidth)

            ScrollView {
                VStack(spacing: 16) {
                    SpectrumChartView(
                        mode: mode,
                        measurement: displayedMeasurement,
                        measurementName: displayedMeasurementName,
                        comparison: comparing ? ReflectanceHistorySpectrum(
                            entries: comparisonEntries, usesPracticalRange: usesPracticalSpectrumRange
                        ) : nil,
                        calibrationCompleted: session.calibrationCompleted,
                        usesPracticalSpectrumRange: usesPracticalSpectrumRange,
                        yAxisConfiguration: spectrumYAxisConfiguration
                    )

                    if mode == .reflectance {
                        if comparing {
                            Text("複数選択モード")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Color(nsColor: .selectedTextColor))
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity)
                                .background(Color(nsColor: .selectedTextBackgroundColor))
                            ReflectanceHistoryComparisonView(entries: comparisonEntries, diagram: $comparisonDiagram)
                        }
                        ReflectanceIlluminantSpectrumView(
                            isPresented: !comparing,
                            measurement: displayedMeasurement,
                            usesPracticalSpectrumRange: usesPracticalSpectrumRange,
                            userIlluminantStore: userIlluminantStore
                        )
                        ReflectanceSimilarSwatchesView(
                            isPresented: !comparing, measurement: displayedMeasurement
                        )
                    } else {
                        LightingRenderingStackView(measurement: displayedMeasurement)
                    }
                }
                .padding(18)
            }
            .frame(minWidth: 540, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            VStack(spacing: 0) {
                CalibrationStatusView(
                    mode: mode,
                    session: session,
                    displayedMeasurement: displayedMeasurement,
                    displayedInstrumentIdentity: displayedEntry?.instrumentIdentity
                        ?? session.instrumentIdentity,
                    comparisonHasPracticalRange: comparisonEntries.contains {
                        $0.measurement.validatedPracticalSpectrumRange != nil
                    },
                    usesPracticalSpectrumRange: $usesPracticalSpectrumRange,
                    spectrumYAxisConfiguration: spectrumYAxisConfigurationBinding,
                    namesMeasurementsAfterCapture: $namesMeasurementsAfterCapture,
                    onConnectInstrument: onConnectInstrument
                )
                    .padding(16)

                sidebarTabPicker
                sidebarContent

                MeasurementExportFooter(
                    mode: mode,
                    availability: exportAvailability,
                    isExporting: isExporting,
                    onExport: presentMeasurementExportPanel
                )
                .id(mode)
            }
            .frame(minWidth: 440, idealWidth: 440, maxWidth: 440, maxHeight: .infinity)
        }
    }

    private var sidebarTabPicker: some View {
        Picker("右パネル表示", selection: $selectedSidebarTab) {
            Text("測定値")
                .tag(MeasurementSidebarTab.measurementValues)
            Text("spotread詳細ログ")
                .tag(MeasurementSidebarTab.spotreadLog)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityLabel("右パネルの表示")
        .accessibilityIdentifier("measurement-sidebar-tab-picker")
    }

    @ViewBuilder
    private var sidebarContent: some View {
        switch selectedSidebarTab {
        case .measurementValues:
            MeasurementDetailsView(
                measurement: displayedMeasurement,
                calibrationCompleted: session.calibrationCompleted
            )
            .disabled(comparesReflectanceHistory)
            .opacity(comparesReflectanceHistory ? 0.4 : 1)
        case .spotreadLog:
            SpotreadDebugWindowView(session: session)
        }
    }

    @ViewBuilder
    private var measurementHistory: some View {
        if mode == .reflectance {
            MeasurementHistoryView(
                historyStore: historyStore,
                averagingMeasurement: session.averagingAccumulator.latestAcceptedMeasurement,
                averagingAcceptedCount: session.isAveragingMeasurement
                    ? session.averagingAccumulator.acceptedCount
                    : nil,
                canExportSelectedSwatches: canExportSelectedSwatches,
                onExportSelectedSwatches: exportSelectedSwatches,
                onRequestDelete: requestHistoryDeletion,
                onExportDateGroup: exportDateGroup
            )
        } else {
            LightingMeasurementHistoryView(
                mode: mode,
                historyStore: historyStore,
                averagingMeasurement: session.averagingAccumulator.latestAcceptedMeasurement,
                averagingAcceptedCount: session.isAveragingMeasurement
                    ? session.averagingAccumulator.acceptedCount
                    : nil,
                usesPracticalSpectrumRange: usesPracticalSpectrumRange,
                spectrumYAxisConfiguration: spectrumYAxisConfiguration,
                onRequestDelete: requestHistoryDeletion,
                onExportDateGroup: exportDateGroup
            )
        }
    }

    private var spectrumYAxisConfiguration: SpectrumYAxisConfiguration {
        spectrumYAxisConfigurations[mode]
            ?? SpectrumYAxisConfiguration.initial(for: mode)
    }

    private var spectrumYAxisConfigurationBinding: Binding<SpectrumYAxisConfiguration> {
        Binding(
            get: { spectrumYAxisConfiguration },
            set: { configuration in
                spectrumYAxisConfigurations[mode] = configuration
            }
        )
    }

    private var busyPresentation: InstrumentBusyPresentation? {
        switch session.phase {
        case .launching:
            InstrumentBusyPresentation(
                title: String(localized: "測定器に接続中"),
                detail: String(localized: "接続と初期化が終わるまで測定器を操作しないでください。")
            )
        case .calibrating:
            InstrumentBusyPresentation(
                title: String(localized: "キャリブレーション中"),
                detail: String(localized: "完了するまで測定器を動かしたり操作したりしないでください。")
            )
        case .measuring:
            InstrumentBusyPresentation(
                title: session.isFinalizingAveragingMeasurement
                    ? String(localized: "平均値を再計算中")
                    : String(localized: "測定中"),
                detail: session.isFinalizingAveragingMeasurement
                    ? String(localized: "平均スペクトルから測色値と演色評価値を再計算しています。")
                    : String(localized: "測定器を動かさないでください。")
            )
        case .recovering:
            InstrumentBusyPresentation(
                title: String(localized: "spotreadの応答を待っています"),
                detail: String(localized: "待機画面が消えるまで測定器を操作しないでください。")
            )
        default:
            nil
        }
    }

    private var displayedMeasurement: SpotMeasurement? {
        if session.isAveragingMeasurement && !comparesReflectanceHistory {
            return session.latestMeasurement ?? displayedEntry?.measurement
        }
        return displayedEntry?.measurement ?? session.latestMeasurement
    }

    private var displayedEntry: MeasurementHistoryEntry? {
        historyStore.selectedEntry(for: mode)
    }

    private var displayedMeasurementName: String? {
        guard let displayedEntry,
              displayedEntry.measurement == displayedMeasurement else {
            return nil
        }
        return displayedEntry.name
    }

    private var selectedEntries: [MeasurementHistoryEntry] {
        historyStore.selectedEntries(for: mode)
    }

    private var exportAvailability: MeasurementExportAvailability {
        MeasurementExportAvailability(entries: selectedEntries)
    }

    private var canExportSelectedSwatches: Bool {
        mode == .reflectance && selectedLabSwatches.isEmpty == false
    }

    private var selectedLabSwatches: [AdobeLabSwatch] {
        let orderedEntries = historyStore.orderedEntries(for: .reflectance)
        let selectedEntries = historyStore.selectedEntries(for: .reflectance)
        let baseNames = MeasurementExportFileNamer.baseNames(
            for: selectedEntries,
            orderedEntries: orderedEntries
        )
        guard selectedEntries.isEmpty == false,
              selectedEntries.allSatisfy({ $0.measurement.lab != nil }) else {
            return []
        }

        return selectedEntries
            .compactMap { entry in
                guard let lab = entry.measurement.lab,
                      let swatchName = baseNames[entry.id] else { return nil }
                return AdobeLabSwatch(
                    name: swatchName,
                    lab: lab
                )
            }
    }

    private func exportSelectedSwatches() {
        let swatches = selectedLabSwatches
        guard swatches.isEmpty == false else {
            presentExportError(String(localized: "Lab値を持つカードだけを1枚以上選択してください。"))
            return
        }

        do {
            let data = try AdobeSwatchExchangeEncoder.encode(swatches: swatches)
            let fileName = selectedSwatchExportFileName
            // Context-menu actions run while AppKit is tracking the menu.
            // Present only after the menu has closed.
            RunLoop.main.perform(inModes: [.default]) {
                Task { @MainActor in
                    presentSwatchSavePanel(
                        data: data,
                        fileName: fileName
                    )
                }
            }
        } catch {
            presentExportError(error.localizedDescription)
        }
    }

    private var selectedSwatchExportFileName: String {
        let orderedEntries = historyStore.orderedEntries(for: .reflectance)
        let selectedEntries = historyStore.selectedEntries(for: .reflectance)
        return MeasurementExportFileNamer.combinedSwatchFileName(
            for: selectedEntries,
            orderedEntries: orderedEntries
        )
    }

    private func presentSwatchSavePanel(
        data: Data,
        fileName: String,
        message: String = String(localized: "選択した履歴カードをLab特色スウォッチとして書き出します。")
    ) {
        let panel = NSSavePanel()
        panel.title = String(localized: "Lab特色スウォッチを書き出し")
        panel.message = message
        panel.prompt = String(localized: "書き出し")
        panel.nameFieldLabel = String(localized: "ファイル名:")
        panel.allowedContentTypes = [.adobeSwatchExchange]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.canSelectHiddenExtension = true
        panel.nameFieldStringValue = MeasurementExportFileNamer.swatchSuggestedName(for: fileName)

        let completionHandler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let destinationURL = panel.url else { return }

            do {
                try data.write(to: destinationURL, options: .atomic)
            } catch {
                presentExportError(error.localizedDescription)
            }
        }

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(
                for: window,
                completionHandler: completionHandler
            )
        } else {
            panel.begin(completionHandler: completionHandler)
        }
    }

    private func presentMeasurementExportPanel(
        options: MeasurementExportOptions
    ) {
        var exportOptions = options
        exportOptions.usesPracticalSpectrumRange = usesPracticalSpectrumRange
        exportOptions.spectrumYAxisConfiguration = spectrumYAxisConfiguration
        let entries = selectedEntries
        guard MeasurementExportAvailability(entries: entries).canExport(
            mode: mode,
            options: exportOptions
        ) else {
            presentExportError(String(localized: "書き出す履歴カードと項目を選択してください。"))
            return
        }
        let orderedEntries = historyStore.orderedEntries(for: mode)

        let panel = NSOpenPanel()
        panel.title = String(localized: "測定履歴を書き出し")
        panel.message = String(localized: "選択した履歴カードの書き出し先を選択してください。")
        panel.prompt = String(localized: "書き出し")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        let completionHandler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let directoryURL = panel.url else { return }

            isExporting = true
            Task { @MainActor in
                await Task.yield()
                defer { isExporting = false }

                let didAccess = directoryURL.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        directoryURL.stopAccessingSecurityScopedResource()
                    }
                }

                do {
                    try MeasurementExporter.export(
                        entries: entries,
                        orderedEntries: orderedEntries,
                        mode: mode,
                        options: exportOptions,
                        to: directoryURL
                    )
                } catch {
                    presentExportError(error.localizedDescription)
                }
            }
        }

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(
                for: window,
                completionHandler: completionHandler
            )
        } else {
            panel.begin(completionHandler: completionHandler)
        }
    }

    private func exportDateGroup(_ group: MeasurementHistoryDateGroup) {
        guard isExporting == false,
              MeasurementHistoryDateExporter.canExport(group, mode: mode) else { return }
        let orderedEntries = historyStore.orderedEntries(for: mode)
        let exportMode = mode
        let practicalRange = usesPracticalSpectrumRange
        let yAxis = spectrumYAxisConfiguration

        do {
            // Capture data/settings before the menu closes or the instrument adds a reading.
            let swatchFile = mode == .reflectance
                ? try MeasurementHistoryDateExporter.swatchFile(for: group, orderedEntries: orderedEntries)
                : nil
            RunLoop.main.perform(inModes: [.default]) {
                Task { @MainActor in
                    if let swatchFile {
                        presentSwatchSavePanel(
                            data: swatchFile.data, fileName: swatchFile.name,
                            message: String(localized: "\(group.exportName)の履歴をLab特色スウォッチグループとして書き出します。")
                        )
                    } else {
                        presentDateGroupExportPanel(
                            group, orderedEntries: orderedEntries, mode: exportMode,
                            usesPracticalSpectrumRange: practicalRange, yAxisConfiguration: yAxis
                        )
                    }
                }
            }
        } catch {
            presentExportError(error.localizedDescription)
        }
    }

    private func presentDateGroupExportPanel(
        _ group: MeasurementHistoryDateGroup,
        orderedEntries: [MeasurementHistoryEntry],
        mode: MeasurementMode,
        usesPracticalSpectrumRange: Bool,
        yAxisConfiguration: SpectrumYAxisConfiguration
    ) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "\(group.exportName)の履歴を書きだし")
        panel.message = String(localized: "書き出し先を選択してください。「\(group.exportName)」フォルダに、ドラッグ書き出しと同じ内容を保存します。")
        panel.prompt = String(localized: "書き出し")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        let completionHandler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let parentDirectory = panel.url else { return }
            isExporting = true
            Task { @MainActor in
                await Task.yield()
                defer { isExporting = false }
                let didAccess = parentDirectory.startAccessingSecurityScopedResource()
                defer {
                    if didAccess { parentDirectory.stopAccessingSecurityScopedResource() }
                }
                do {
                    try MeasurementHistoryDateExporter.exportLightingGroup(
                        group, orderedEntries: orderedEntries, mode: mode,
                        usesPracticalSpectrumRange: usesPracticalSpectrumRange,
                        yAxisConfiguration: yAxisConfiguration, to: parentDirectory
                    )
                } catch {
                    presentExportError(error.localizedDescription)
                }
            }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window, completionHandler: completionHandler)
        } else {
            panel.begin(completionHandler: completionHandler)
        }
    }

    private func requestHistoryDeletion(
        _ candidateIDs: Set<MeasurementHistoryEntry.ID>,
        _ confirmationTitle: String
    ) {
        let entryIDs = historyStore.deletableEntryIDs(in: candidateIDs, for: mode)
        guard entryIDs.isEmpty == false else { return }
        let request = MeasurementHistoryDeletionRequest(
            mode: mode, entryIDs: entryIDs, confirmationTitle: confirmationTitle
        )
        // Do not retarget an open confirmation if selection or the date group changes.
        RunLoop.main.perform(inModes: [.default]) {
            Task { @MainActor in
                pendingHistoryDeletion = request
                showsHistoryDeletionConfirmation = true
            }
        }
    }

    private func presentExportError(_ message: String) {
        exportErrorMessage = message
        showsExportError = true
    }

    private func deleteAllHistoryForCurrentMode() {
        _ = historyStore.removeAllEntries(for: mode)
    }
}

private struct MeasurementHistoryDeletionRequest: Sendable {
    let mode: MeasurementMode
    let entryIDs: Set<MeasurementHistoryEntry.ID>
    let confirmationTitle: String
}

private struct InstrumentBusyPresentation {
    let title: String
    let detail: String
}

private struct InstrumentBusyOverlay: View {
    @ScaledMetric(relativeTo: .title2) private var diameter = 250.0
    let presentation: InstrumentBusyPresentation
    let canCancelConnection: Bool
    let onCancelConnection: () -> Void
    let onForceRestart: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.12))

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                    .scaleEffect(1.5)

                Text(presentation.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)

                Text(presentation.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if canCancelConnection {
                    Button("キャンセル", action: onCancelConnection)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("cancel-instrument-connection")
                }

                Button("spotreadを強制再起動", action: onForceRestart)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(22)
            .frame(width: diameter, height: diameter)
            .background(.regularMaterial, in: Circle())
            .overlay {
                Circle()
                    .stroke(.tint.opacity(0.35), lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(presentation.title)
            .accessibilityHint(presentation.detail)
        }
    }
}
