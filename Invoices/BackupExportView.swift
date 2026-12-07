import SwiftUI
import UniformTypeIdentifiers

struct ExportPayload: Identifiable { var id = UUID(); var bytes: Data; var filename: String; var sample: PremiumFeature? = nil }
struct BackupExportView: View {
    @EnvironmentObject private var model: AppModel
    @State private var output: ExportPayload?
    @State private var importing = false
    @State private var pending: BackupData?
    @State private var replacing = false
    var body: some View {
        Form {
            Section {
                Button(L.t("Export backup")) {
                    model.usePremium(.backup) { sample in
                        do {
                            output = ExportPayload(bytes: try Backup.export(model.backup), filename: "Invoices-" + Date().formatted(.iso8601.year().month().day()) + ".invoicesbackup", sample: sample ? .backup : nil)
                        } catch { model.error = L.t("The backup could not be created. Try exporting fewer photos.") }
                    }
                }.accessibilityIdentifier("backup.export")
                Button(L.t("Restore backup")) { importing = true }.accessibilityIdentifier("backup.import")
                Button(L.t("Export CSV")) {
                    model.usePremium(.dataExport) { sample in
                        do {
                            let b = model.backup
                            let archive = try ZipStore.archive(CSV.exports(documents: b.documents, clients: b.clients, items: b.items))
                            output = ExportPayload(bytes: archive, filename: "Invoices-CSV.zip", sample: sample ? .dataExport : nil)
                        } catch { model.error = L.t("The export could not be created.") }
                    }
                }.accessibilityIdentifier("backup.csv")
            } footer: { Text(L.t("Backup includes all documents, clients, items, photos, logo and signatures. Store it somewhere safe.")) }
            Section(L.t("Reports and exports")) {
                Button(L.t("Export this month's report CSV")) {
                    model.usePremium(.reportExport) { sample in
                        let currency = model.business.settings.currencyCode
                        let interval = Reports.interval(containing: model.now, period: "month")
                        let report = Reports.calculate(model.currentBusinessDocuments.map(DocumentRecord.init), currency: currency, interval: interval)
                        output = ReportFiles.csv(report, currency: currency, interval: interval, sample: sample)
                    }
                }.accessibilityIdentifier("backup.reportCSV")
                Button(L.t("Export this year's PDFs")) {
                    model.usePremium(.batchPDF) { sample in
                        do { output = try ReportFiles.pdfs(model: model, containing: model.now, sample: sample) }
                        catch { model.error = L.t("The export could not be created.") }
                    }
                }.accessibilityIdentifier("backup.pdfs")
            }
            if let backup = pending {
                Section(L.t("Backup preview")) {
                    Text(L.f("%d documents · %d clients · %d items", backup.documents.count, backup.clients.count, backup.items.count)).accessibilityIdentifier("backup.preview")
                    Button(L.t("Merge · keep existing IDs")) { restore(backup, replace: false) }.accessibilityIdentifier("backup.merge")
                    if replacing {
                        Text(L.t("Replace removes all current documents, clients and items. Export a backup first.")).foregroundStyle(Design.red)
                        Button(L.t("Replace all data now"), role: .destructive) { restore(backup, replace: true) }.accessibilityIdentifier("backup.replaceConfirm")
                        Button(L.t("Cancel")) { replacing = false }.accessibilityIdentifier("backup.cancel")
                    } else { Button(L.t("Replace all data")) { replacing = true }.accessibilityIdentifier("backup.replace") }
                }
            }
        }.pageBackground().navigationTitle(L.t("Backup & export"))
            .sheet(item: $output) { payload in
                ExportPicker(bytes: payload.bytes, filename: payload.filename, completed: { output = nil },
                             saved: { if let feature = payload.sample { model.finishSample(feature, true) } })
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                do {
                    guard let url = try result.get().first else { return }
                    let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                    pending = try Backup.preview(Backup.readFile(url)); replacing = false
                } catch { model.error = L.t("The backup is invalid, too large or from a newer version.") }
            }
    }
    private func restore(_ backup: BackupData, replace: Bool) { do { try model.restore(backup, replace: replace); pending = nil; replacing = false; model.notify(L.t("Backup restored")) } catch { model.error = L.t("Restore failed. Your previous data was kept.") } }
}
struct CSVImportView: View {
    @EnvironmentObject private var model: AppModel
    var kind: String
    @State private var importing = false
    @State private var preview: CSV.ImportPreview?
    var body: some View {
        Form {
            Button(L.t("Choose CSV")) { importing = true }.accessibilityIdentifier("csv.choose")
            if let value = preview {
                Text(L.f("%d rows found", value.count)).accessibilityIdentifier("csv.count")
                Section(L.t("First 5 rows")) {
                    Text(value.headers.joined(separator: " · ")).font(.caption.bold())
                    ForEach(Array(value.firstFive.enumerated()), id: \.offset) { _, row in Text(row.joined(separator: " · ")).font(.caption) }
                }
                Button(L.t("Import")) {
                    let clients = kind == "clients" ? value.clients() : []
                    let items = kind == "items" ? value.items() : []
                    let withinLimit = (clients.isEmpty || model.clients.count + clients.count <= FreeEdition.libraryLimit)
                        && (items.isEmpty || model.items.count + items.count <= FreeEdition.libraryLimit)
                    guard model.hasPro || withinLimit else { model.openPaywall(); return }
                    model.usePremium(.csvImport) { sample in
                        for client in clients { model.context.insert(client) }
                        for item in items { model.context.insert(item) }
                        model.save()
                        guard model.error == nil else { return }
                        model.finishSample(.csvImport, sample)
                        preview = nil
                        model.notify(L.t("CSV imported"))
                    }
                }.accessibilityIdentifier("csv.import")
            }
        }.pageBackground().navigationTitle(kind == "clients" ? L.t("Import clients CSV") : L.t("Import items CSV"))
            .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .data]) { result in
                do {
                    let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                    preview = try CSV.preview(Backup.readFile(url, limit: 20_000_000))
                } catch { model.error = L.t("Use a UTF-8 CSV with a Name or Description column.") }
            }
    }
}
