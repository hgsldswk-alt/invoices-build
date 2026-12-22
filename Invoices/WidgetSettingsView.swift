import SwiftUI
import WidgetKit

struct WidgetSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected: PremiumFeature?
    @State private var sampleReady = false
    @State private var failed = false

    var body: some View {
        List {
            Section {
                Label(L.t("Small Home Screen widget"), systemImage: "rectangle")
                Text(L.t("Add Invoices from the widget gallery to see your outstanding balance."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L.t("Premium")) {
                Button { activate(.widgetSizes) } label: { Label(L.t("More Home Screen sizes"), systemImage: "rectangle.on.rectangle") }
                    .accessibilityIdentifier("widgets.sizes")
                Button { activate(.widgetStyles) } label: { Label(L.t("More widget styles"), systemImage: "rectangle.grid.1x2") }
                    .accessibilityIdentifier("widgets.styles")
                Button { activate(.lockScreenWidget) } label: { Label(L.t("Lock Screen widgets"), systemImage: "lock.rectangle") }
                    .accessibilityIdentifier("widgets.lockScreen")
            }
            if selected != nil {
                Section {
                    Text(L.t("Add Invoices from the widget gallery.")).font(.headline)
                    if sampleReady {
                        Text(L.t("Your next widget update will show a sample with your data."))
                    }
                }
            }
            if failed { Text(L.t("The widget could not be prepared. Please try again.")).foregroundStyle(Design.red) }
        }.pageBackground().navigationTitle(L.t("Widgets")).premiumPresentation(.widgets)
            .onAppear {
                if let feature = model.requestedWidgetFeature {
                    model.requestedWidgetFeature = nil
                    activate(feature)
                }
            }
    }

    private func activate(_ feature: PremiumFeature) {
        if !model.hasPro {
            if WidgetSample.wasClaimed(feature) { model.finishSample(feature, true) }
            else if WidgetSample.isAvailable(feature) {
                selected = feature
                sampleReady = true
                return
            }
        }
        model.usePremium(feature, scope: .widgets) { sample in
            do {
                if sample {
                    try WidgetSample.grant(feature)
                    WidgetCenter.shared.reloadAllTimelines()
                }
                selected = feature
                sampleReady = sample
                failed = false
            } catch { failed = true }
        }
    }
}
