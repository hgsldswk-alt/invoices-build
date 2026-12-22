import SwiftUI
import PhotosUI

struct SettingsPage: View {
    @EnvironmentObject private var model: AppModel
    var route: SettingsRoute
    @State private var logo: PhotosPickerItem?
    @State private var signature = false
    @State private var logoPicker = false
    @State private var logoSample = false
    @State private var ownSignatureSample = false
    @State private var advancedReminders = true
    @State private var saveTask: Task<Void, Never>?
    @State private var color = Color(uiColor: PDFRenderer.color("1F5B4A"))
    @State private var code = ""
    @State private var sharedCode = ""
    @State private var pasteCount = -1
    @State private var hasPaste = false
    @State private var share: TextShare?
    private var settings: BusinessSettings { model.business.settings }
    var body: some View {
        Form {
            switch route {
            case .business: businessFields
            case .profiles: profileFields
            case .defaults: defaultFields
            case .payments: paymentFields
            case .style: styleFields
            case .reminders: reminderFields
            case .cloud: cloudFields
            case .lock: lockFields
            case .about: aboutFields
            }
        }.pageBackground().navigationTitle(route.title)
            .onChange(of: BusinessRecord(model.business)) { _, _ in
                saveTask?.cancel(); saveTask = Task { try? await Task.sleep(nanoseconds: 500_000_000); guard !Task.isCancelled else { return }; model.save() }
            }
            .onDisappear { saveTask?.cancel(); model.save(); model.reschedule() }
            .photosPicker(isPresented: $logoPicker, selection: $logo, matching: .images)
            .onChange(of: logo) { _, value in
                let profile = model.business
                let sampled = logoSample
                Task {
                    guard let bytes = try? await value?.loadTransferable(type: Data.self),
                          let image = UIImage(data: bytes)?.preparedPhoto()?.pngData() else { return }
                    if sampled {
                        model.applyStyleSample(to: nil, feature: .logo) { $0.logo = image }
                    } else {
                        profile.logo = image
                        model.save()
                    }
                    logo = nil
                }
            }
            .onChange(of: color) { _, value in if model.hasPro, let rgb = UIColor(value).cgColor.components, rgb.count >= 3 { model.business.settings.accentColorHex = String(format: "%02X%02X%02X", Int(rgb[0] * 255), Int(rgb[1] * 255), Int(rgb[2] * 255)) } }
            .onAppear { color = Color(uiColor: PDFRenderer.color(settings.accentColorHex)); advancedReminders = model.preferences.object(forKey: "reminders.advanced") as? Bool ?? true; refreshPaste() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refreshPaste() }
            .sheet(isPresented: $signature) {
                SignatureSheet(title: L.t("My signature")) { bytes in
                    if ownSignatureSample {
                        model.applyStyleSample(to: nil, feature: .ownSignature) { $0.ownSignature = bytes }
                    } else { model.business.signature = bytes; model.save() }
                }
            }
            .sheet(item: $share) { StyleCodeScreen(code: $0.text) }
    }
    private var businessFields: some View {
        Group {
            TextField(L.t("Business name"), text: $model.business.name).accessibilityIdentifier("business.name")
            TextField(L.t("Email"), text: $model.business.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            TextField(L.t("Phone"), text: $model.business.phone).keyboardType(.phonePad)
            TextField(L.t("Address"), text: $model.business.address, axis: .vertical)
            TextField(L.t("Website"), text: $model.business.website).keyboardType(.URL).textInputAutocapitalization(.never)
            TextField(L.t("Tax ID label"), text: $model.business.taxIDLabel)
            TextField(L.t("Tax ID"), text: $model.business.taxID)
            Section(L.t("Logo")) {
                if let data = model.business.logo, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFit().frame(height: 80); Button(L.t("Remove logo")) { model.business.logo = nil }.accessibilityIdentifier("SettingsPage.button.51") }
                Button(L.t("Choose logo")) {
                    model.usePremium(.logo) { sample in logoSample = sample; logoPicker = true }
                }.accessibilityIdentifier("business.logo")
            }
            Section(L.t("My signature")) {
                if let bytes = model.business.signature, let image = UIImage(data: bytes) { Image(uiImage: image).resizable().scaledToFit().frame(height: 70) }
                Button(L.t("Draw signature")) { model.usePremium(.ownSignature) { sample in ownSignatureSample = sample; signature = true } }.accessibilityIdentifier("business.signature")
            }
        }
    }
    private var profileFields: some View {
        Section {
            ForEach(model.businesses) { profile in
                Button {
                    model.selectBusiness(profile)
                } label: {
                    HStack {
                        Text(profile.name.isEmpty ? L.t("Untitled business") : profile.name)
                        Spacer()
                        if model.business.id == profile.id { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                }.accessibilityIdentifier("business.profile." + profile.id.uuidString)
            }
            Button(L.t("Add business profile")) { model.createBusiness() }.accessibilityIdentifier("business.addProfile")
        } footer: {
            Text(L.t("Choose a profile here, then edit its details in Business. Existing documents keep their original business."))
        }
    }

    private var defaultFields: some View {
        Group {
            CurrencyPicker(value: $model.business.settings.currencyCode)
            Picker(L.t("Paper size"), selection: $model.business.settings.paperSize) { Text("Letter").tag("letter"); Text("A4").tag("a4") }
            Picker(L.t("PDF language"), selection: $model.business.settings.pdfLanguage) { Text("English").tag("en"); Text(L.t("Simplified Chinese")).tag("zh-Hans"); Text(L.t("Traditional Chinese")).tag("zh-Hant"); Text("Deutsch").tag("de"); Text("Italiano").tag("it") }.accessibilityIdentifier("defaults.pdfLanguage")
            Picker(L.t("Invoice title"), selection: $model.business.settings.invoiceTitle) { ForEach(["Invoice","Tax Invoice","Bill"], id: \.self) { Text(L.t($0)).tag($0) } }
            Picker(L.t("Estimate wording"), selection: $model.business.settings.estimateWord) { Text(L.t("Estimate")).tag("Estimate"); Text(L.t("Quote")).tag("Quote") }
            Section(L.t("Numbering")) {
                TextField(L.t("Invoice prefix"), text: $model.business.settings.invoicePrefix)
                Stepper(L.f("Next invoice: %d", settings.nextInvoiceNumber), value: $model.business.settings.nextInvoiceNumber, in: 1...999999)
                TextField(L.t("Estimate prefix"), text: $model.business.settings.estimatePrefix)
                Stepper(L.f("Next estimate: %d", settings.nextEstimateNumber), value: $model.business.settings.nextEstimateNumber, in: 1...999999)
            }
            Section(L.t("Payment terms")) { Stepper(L.term(settings.defaultTerms), value: $model.business.settings.defaultTerms, in: 0...365) }
            Section(L.t("Taxes")) {
                TextField(L.t("Tax name"), text: $model.business.settings.defaultTax1.name)
                DecimalField(title: L.t("Tax rate"), value: $model.business.settings.defaultTax1.rate)
                TextField(L.t("Second tax name"), text: $model.business.settings.defaultTax2.name)
                DecimalField(title: L.t("Second tax rate"), value: $model.business.settings.defaultTax2.rate)
                Toggle(L.t("Compound second tax"), isOn: $model.business.settings.defaultTax2.compound)
                Toggle(L.t("Prices include tax"), isOn: $model.business.settings.pricesIncludeTax)
            }
            TextField(L.t("Default notes"), text: $model.business.settings.defaultNotes, axis: .vertical)
            TextField(L.t("Default terms"), text: $model.business.settings.defaultTermsText, axis: .vertical)
        }
    }
    private var paymentFields: some View {
        Group {
            TextField(L.t("Payment instructions"), text: $model.business.settings.payInstructions, axis: .vertical).accessibilityIdentifier("payments.instructions")
            Section(L.t("Payment links · up to 3")) {
                ForEach(settings.payLinks) { link in
                    TextField(L.t("Link title"), text: linkBinding(link.id, \.title))
                    TextField(L.t("HTTPS URL"), text: linkBinding(link.id, \.url)).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if link.validURL == nil && !link.url.isEmpty { Text(L.t("Enter a valid HTTPS link.")).font(.caption).foregroundStyle(Design.red) }
                    Button(L.t("Remove link")) { model.business.settings.payLinks.removeAll { $0.id == link.id } }.accessibilityIdentifier("payments.remove." + link.id.uuidString)
                }
                if settings.payLinks.count < 3 { Button(L.t("Add link")) { model.business.settings.payLinks.append(PayLink()) }.accessibilityIdentifier("payments.addLink") }
            }
            Picker(L.t("Default send method"), selection: $model.business.settings.sendMethod) { Text(L.t("Email")).tag("email"); Text(L.t("Message")).tag("message"); Text(L.t("Share…")).tag("share") }
            Text(L.t("Links open your own payment provider. The app never handles money.")).font(.caption).foregroundStyle(Design.muted)
        }
    }
    private func linkBinding(_ id: UUID, _ path: WritableKeyPath<PayLink, String>) -> Binding<String> {
        Binding(get: { settings.payLinks.first { $0.id == id }?[keyPath: path] ?? "" }, set: { value in var links = settings.payLinks; if let i = links.firstIndex(where: { $0.id == id }) { links[i][keyPath: path] = value; model.business.settings.payLinks = links } })
    }
    private var styleFields: some View {
        Group {
            Picker(L.t("Template"), selection: Binding(get: { model.hasPro ? settings.template : model.styleSample.template ?? "Classic" }, set: chooseTemplate)) {
                ForEach(ShareCode.templates, id: \.self) { Text(L.t($0)).tag($0) }
            }.accessibilityIdentifier("style.template")
            if model.hasPro {
                ColorPicker(L.t("Accent color"), selection: $color, supportsOpacity: false).accessibilityIdentifier("style.color")
                TextField(L.t("Hex color"), text: $model.business.settings.accentColorHex).textInputAutocapitalization(.characters)
            } else {
                Menu(L.t("Accent color")) {
                    ForEach(Design.colors, id: \.self) { hex in
                        Button { chooseColor(hex) } label: {
                            Text(L.t(colorNames[hex] ?? "Default green"))
                        }.accessibilityIdentifier("style.accent." + hex)
                    }
                }.accessibilityIdentifier("style.color")
            }
            Picker(L.t("Font"), selection: Binding(get: { model.hasPro ? settings.font : model.styleSample.font ?? "System" }, set: chooseFont)) {
                Text(L.t("System")).tag("System"); Text(L.t("Serif")).tag("Serif")
            }.accessibilityIdentifier("style.font")
            Toggle(L.t("Made with footer"), isOn: Binding(get: { model.hasPro ? settings.showMadeWith : !model.styleSample.hideFooter }, set: chooseFooter))
                .accessibilityIdentifier("style.madeWith")
            if !model.hasPro {
                Text(L.t("Style changes are available on one document preview.")).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button(L.t("Share my template")) { do { let value = StyleCode(template: settings.template, accent: settings.accentColorHex, font: settings.font, notes: settings.defaultNotes, terms: settings.defaultTermsText, estimateWord: settings.estimateWord); sharedCode = try ShareCode.encode(value); share = TextShare(text: sharedCode) } catch { model.error = L.t("Could not create a style code.") } }.accessibilityIdentifier("style.share")
                Text(L.t("Only style, notes and terms are shared. Review that text before sharing.")).font(.caption).foregroundStyle(Design.muted)
                TextField(L.t("Invoices style code"), text: $code, axis: .vertical).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("style.code")
                if hasPaste { PasteButton(payloadType: String.self) { strings in code = strings.first ?? "" }.accessibilityIdentifier("style.paste") }
                Button(L.t("Import style")) { importStyle() }.disabled(code.isEmpty).accessibilityIdentifier("style.import")
            }
        }
    }
    private var reminderFields: some View {
        Group {
            Toggle(L.t("Payment reminders"), isOn: Binding(get: { settings.remindersOn }, set: { value in
                model.business.settings.remindersOn = value
                model.save(requestNotifications: value)
            })).accessibilityIdentifier("reminders.enabled")
            Text(L.t("Get a private reminder on the due date.")).font(.caption).foregroundStyle(Design.muted)
            if model.hasPro {
                Toggle(L.t("Early and follow-up reminders"), isOn: $advancedReminders)
                    .accessibilityIdentifier("reminders.advanced")
                    .onChange(of: advancedReminders) { _, value in
                        model.preferences.set(value, forKey: "reminders.advanced")
                        model.reschedule(request: value)
                    }
            } else {
                Button(L.t("Early and follow-up reminders")) { scheduleReminderSample() }
                    .accessibilityIdentifier("reminders.advanced")
            }
            if model.scheduler.denied { Button(L.t("Notifications are off · Open Settings")) { openSystemSettings() }.accessibilityIdentifier("reminders.settings") }
        }
    }
    private var cloudFields: some View {
        Group {
            Toggle(L.t("iCloud sync"), isOn: Binding(get: { model.cloudEnabled }, set: { value in if value && !model.hasPro { model.openPaywall(); return }; model.preferences.set(value, forKey: "cloudEnabled"); model.objectWillChange.send() })).accessibilityIdentifier("cloud.enabled")
            Text(model.cloudStatus).font(.caption)
            Text(L.t("Changes to this switch take effect the next time you open the app.")).font(.caption).foregroundStyle(Design.muted)
        }
    }
    private var lockFields: some View {
        Group {
            Toggle(L.t("Face ID lock"), isOn: Binding(get: { model.faceLock }, set: { value in if value && !model.hasPro { model.openPaywall(); return }; model.preferences.set(value, forKey: "faceLock"); model.objectWillChange.send() })).accessibilityIdentifier("lock.enabled")
            Text(L.t("Use Face ID, Touch ID or your device passcode. The app is covered in the app switcher.")).font(.caption).foregroundStyle(Design.muted)
        }
    }
    private var aboutFields: some View {
        Group {
            Text("Invoices & Estimates Offline").font(.headline)
            Text(L.t("No account. No servers. Your data stays on your iPhone and your own iCloud."))
            Text(L.t("Free forever. Unlock Premium with one purchase."))
            Text(L.t("This app creates business documents. It does not issue government tax receipts or submit electronic invoices."))
            Text("1.0").foregroundStyle(Design.muted)
        }
    }
    private func refreshPaste() { let paste = UIPasteboard.general; guard paste.changeCount != pasteCount else { return }; pasteCount = paste.changeCount; hasPaste = paste.hasStrings }
    private func importStyle() {
        do {
            let style = try ShareCode.decode(code)
            model.usePremium(.styleImport) { sampled in
                if sampled {
                    model.applyStyleSample(to: nil, feature: .styleImport) { $0.template = style.template; $0.accent = style.accent; $0.font = style.font }
                } else {
                    model.business.settings.template = style.template; model.business.settings.accentColorHex = style.accent; model.business.settings.font = style.font ?? "System"
                    model.business.settings.defaultNotes = style.notes; model.business.settings.defaultTermsText = style.terms; model.business.settings.estimateWord = style.estimateWord
                    color = Color(uiColor: PDFRenderer.color(style.accent)); model.save()
                }
                model.notify(L.t("Style imported"))
            }
        } catch { model.error = L.t("That style code is invalid or from a newer version.") }
    }
    private let colorNames = ["1F5B4A": "Default green", "23466B": "Navy", "292929": "Charcoal", "8C4B35": "Terracotta", "655977": "Slate"]
    private func chooseTemplate(_ value: String) {
        if value == "Classic" && !model.hasPro { model.applyStyleSample(to: nil) { $0.template = nil }; return }
        model.usePremium(.template) { sampled in
            if sampled { model.applyStyleSample(to: nil, feature: .template) { $0.template = value } }
            else { model.business.settings.template = value; model.save() }
        }
    }

    private func chooseColor(_ value: String) {
        if value == "1F5B4A" { model.applyStyleSample(to: nil) { $0.accent = nil }; return }
        model.usePremium(.theme) { sampled in
            if sampled { model.applyStyleSample(to: nil, feature: .theme) { $0.accent = value } }
        }
    }

    private func chooseFont(_ value: String) {
        if value == "System" && !model.hasPro { model.applyStyleSample(to: nil) { $0.font = nil }; return }
        model.usePremium(.font) { sampled in
            if sampled { model.applyStyleSample(to: nil, feature: .font) { $0.font = value } }
            else { model.business.settings.font = value; model.save() }
        }
    }

    private func chooseFooter(_ value: Bool) {
        if value && !model.hasPro { model.applyStyleSample(to: nil) { $0.hideFooter = false }; return }
        model.usePremium(.brandFooter) { sampled in
            if sampled { model.applyStyleSample(to: nil, feature: .brandFooter) { $0.hideFooter = true } }
            else { model.business.settings.showMadeWith = value; model.save() }
        }
    }

    private func scheduleReminderSample() {
        model.usePremium(.extraReminders) { sampled in
            guard sampled else { return }
            guard model.enableReminderSample() else { model.error = L.t("Send an unpaid invoice far enough ahead of its due date to use an early reminder."); return }
            model.finishSample(.extraReminders, true)
        }
    }

    private func openSystemSettings() { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
}
struct TextShare: Identifiable { var id = UUID(); var text: String }
struct TextActivitySheet: UIViewControllerRepresentable {
    var text: String
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [text], applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
struct StyleCodeScreen: View {
    @Environment(\.dismiss) private var dismiss
    var code: String
    @State private var share = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let qr = PDFRenderer.qr(code) { Image(uiImage: qr).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 250).padding().background(.white) }
                    Text(code).font(.caption.monospaced()).textSelection(.enabled)
                    Button(L.t("Share my template")) { share = true }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("style.shareCode")
                }.padding(24)
            }.pageBackground().navigationTitle(L.t("Invoices style code"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("Close")) { dismiss() }.accessibilityIdentifier("style.closeCode") } }
                .sheet(isPresented: $share) { TextActivitySheet(text: code) }
        }
    }
}
