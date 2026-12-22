import SwiftUI
import PDFKit

struct PreviewView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var document: Document
    @State private var send: SendPayload?
    private var business: Business { model.business(for: document) }
    private var sample: PDFStyleSample { model.pdfSample(for: document) }
    private var templateName: String { model.hasPro ? business.settings.template : sample.template ?? "Classic" }
    private var accent: String { model.hasPro ? business.settings.accentColorHex : sample.accent ?? "1F5B4A" }
    private var pdf: Data {
        PDFRenderer.render(document: DocumentRecord(document), business: BusinessRecord(business), entitlement: model.entitlement, sample: sample)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(ShareCode.templates, id: \.self) { template in
                            Button(L.t(template)) { chooseTemplate(template) }
                                .font(.caption).padding(.horizontal, 13).padding(.vertical, 8).background(templateName == template ? Color.white : Color.white.opacity(0.1), in: Capsule()).foregroundStyle(templateName == template ? .black : .white).accessibilityIdentifier("template." + template)
                        }
                    }.padding(.horizontal, 18)
                }
                HStack(spacing: 12) {
                    ForEach(Design.colors, id: \.self) { hex in Button { chooseAccent(hex) } label: { Circle().fill(Color(uiColor: PDFRenderer.color(hex))).frame(width: 25, height: 25).padding(4).overlay(Circle().stroke(.white.opacity(accent == hex ? 1 : 0), lineWidth: 2)) }.accessibilityLabel(hex).accessibilityIdentifier("accent." + hex) }
                }
                PDFCanvas(bytes: pdf).padding(.horizontal, 16).accessibilityIdentifier("pdf.canvas")
                HStack {
                    Button(L.t("Print")) { send = SendPayload.make(document, model: model, method: "print") }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("preview.print")
                    Button(L.t("Send")) { send = SendPayload.make(document, model: model, method: business.settings.sendMethod) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("preview.send")
                }.padding(.horizontal, 20).padding(.bottom, 12)
            }.padding(.top, 8).background(Color(uiColor: .darkGray)).navigationTitle(L.t("Preview")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("Edit")) { dismiss() }.foregroundStyle(.white).accessibilityIdentifier("preview.close") }; ToolbarItem(placement: .topBarTrailing) { if document.kind == "invoice" && document.totals.balance > 0 { Button(L.t("Mark paid")) { model.markPaid(document) }.foregroundStyle(.white).accessibilityIdentifier("preview.paid") } } }
                .premiumPresentation(.preview)
                .sheet(item: $send) { payload in SendSheet(payload: payload) { success in if success { model.sent(document) } } }
        }
    }

    private func chooseTemplate(_ template: String) {
        if template == "Classic" && !model.hasPro {
            model.applyStyleSample(to: document) { $0.template = nil }
            return
        }
        model.usePremium(.template, scope: .preview) { sampled in
            if sampled { model.applyStyleSample(to: document, feature: .template) { $0.template = template } }
            else { business.settings.template = template; model.save() }
        }
    }

    private func chooseAccent(_ hex: String) {
        if hex == "1F5B4A" && !model.hasPro {
            model.applyStyleSample(to: document) { $0.accent = nil }
            return
        }
        model.usePremium(.theme, scope: .preview) { sampled in
            if sampled { model.applyStyleSample(to: document, feature: .theme) { $0.accent = hex } }
            else { business.settings.accentColorHex = hex; model.save() }
        }
    }
}
struct PDFCanvas: UIViewRepresentable {
    var bytes: Data
    func makeUIView(context: Context) -> PDFView { let view = PDFView(); view.autoScales = true; view.displayMode = .singlePageContinuous; view.backgroundColor = .darkGray; view.minScaleFactor = 0.2; view.maxScaleFactor = 8; return view }
    func updateUIView(_ uiView: PDFView, context: Context) {
        guard context.coordinator.bytes != bytes else { return }
        uiView.document = PDFDocument(data: bytes); context.coordinator.bytes = bytes
        uiView.autoScales = true
        DispatchQueue.main.async { let fit = uiView.scaleFactorForSizeToFit; if fit > 0 { uiView.scaleFactor = fit } }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var bytes: Data? }
}
