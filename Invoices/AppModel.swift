import Foundation
import SwiftData
import SwiftUI
import WidgetKit

@MainActor final class AppModel: ObservableObject {
    let container: ModelContainer
    let context: ModelContext
    let ephemeral: Bool
    let preferences: UserDefaults
    let scheduler: ReminderScheduler
    let purchases = PurchaseStore()
    @Published var documents: [Document] = []
    @Published var clients: [Client] = []
    @Published var items: [Item] = []
    @Published var business: Business
    @Published private(set) var businesses: [Business] = []
    private var primaryBusinessID: UUID?
    @Published var selected: Document?
    @Published var section = "invoices"
    @Published var revision = 0
    @Published var entitlement = Entitlement()
    @Published var error: String?
    @Published var cloudStatus = ""
    @Published var now = Date()
    @Published var toast: String?
    @Published var milestone: String?
    @Published var showMilestone = false
    @Published var showInvite = false
    @Published var showWidgetSettings = false
    var requestedWidgetFeature: PremiumFeature?
    @Published var styleSample = PDFStyleSample()
    private var styleSampleDocumentID: UUID?
    @Published var showWelcomePaywall = false
    @Published var paywallScope: PremiumScope?
    @Published var premiumPrompt: PremiumPrompt?
    @Published var pendingReminder: UUID?
    @Published var shouldReview = false
    var undoAction: (() -> Void)?
    private var toastTask: Task<Void, Never>?
    @Published private(set) var welcomeEligible: Bool
    private var preservedHistoryThrough: Date?
    private var preservedRestoredHistory = Set<UUID>()
    var samples: PremiumSamples { PremiumSamples(preferences: preferences) }
    var hasPaywall: Bool { showWelcomePaywall || paywallScope != nil || premiumPrompt != nil }
    var canAddDocument: Bool { hasPro || liveDocuments.count < FreeEdition.documentLimit }
    var canAddClient: Bool { hasPro || clients.count < FreeEdition.libraryLimit }
    var canAddItem: Bool { hasPro || items.count < FreeEdition.libraryLimit }
    var hasPro: Bool { entitlement.hasPro() }
    var liveDocuments: [Document] { documents.filter { $0.deletedAt == nil } }
    var currentBusinessDocuments: [Document] {
        guard hasPro, businesses.count > 1 else { return liveDocuments }
        return liveDocuments.filter { business(for: $0).id == business.id }
    }
    var receivableDocuments: [Document] {
        let invoices = liveDocuments.filter { $0.kind == "invoice" }
        let ids = Set(invoices.map(\.id))
        return invoices.filter { d in d.depositParentID.map { !ids.contains($0) } ?? true }
    }
    var cloudEnabled: Bool { preferences.bool(forKey: "cloudEnabled") }
    var faceLock: Bool { preferences.bool(forKey: "faceLock") }
    private struct Startup {
        let inMemory: Bool
        let preferences: UserDefaults
        let entitlement: Entitlement
        let cloudID: String?
        let hadEntitlement: Bool

        init(inMemory: Bool) {
            self.inMemory = inMemory
            let args = ProcessInfo.processInfo.arguments
            let welcomeTestID = args.contains("-uitest-fresh") && args.contains("-uitest-welcome")
                ? ProcessInfo.processInfo.environment["INVOICES_WELCOME_TEST_ID"] : nil
            preferences = inMemory ? UserDefaults(suiteName: "invoices.ephemeral." + (welcomeTestID ?? UUID().uuidString))! : .standard
            if inMemory { preferences.set(false, forKey: "cloudEnabled") }
            let data = preferences.data(forKey: "entitlement")
            hadEntitlement = data != nil
            entitlement = data.flatMap { try? JSONDecoder().decode(Entitlement.self, from: $0) } ?? Entitlement()
            if !inMemory && preferences.bool(forKey: "cloudEnabled") && entitlement.hasPro() {
                cloudID = Bundle.main.object(forInfoDictionaryKey: "InvoicesCloudContainer") as? String ?? "iCloud.com.hgsldswk.invoices"
            } else {
                cloudID = nil
            }
        }
    }

    private struct OpenedStorage: Sendable {
        let container: ModelContainer
        let status: String
        let legacyStart: Date?
    }

    static func load(scheduler: ReminderScheduler) async throws -> AppModel {
        let startup = Startup(inMemory: Launch.ephemeral)
        let storage = try await Task.detached(priority: .userInitiated) { [inMemory = startup.inMemory, cloudID = startup.cloudID] in
            try AppModel.openStorage(inMemory: inMemory, cloudID: cloudID)
        }.value
        return try AppModel(startup: startup, storage: storage, scheduler: scheduler)
    }

    convenience init(inMemory: Bool) throws {
        let startup = Startup(inMemory: inMemory)
        let storage = try Self.openStorage(inMemory: inMemory, cloudID: startup.cloudID)
        try self.init(startup: startup, storage: storage, scheduler: ReminderScheduler())
    }

    private nonisolated static func openStorage(inMemory: Bool, cloudID: String?) throws -> OpenedStorage {
        let schema = Schema([Business.self,Client.self,Item.self,Document.self,LineItem.self,Payment.self,Attachment.self])
        let container: ModelContainer
        let status: String
        do {
            container = try ModelContainer(for: schema, configurations: [ModelConfiguration("Invoices", schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: cloudID.map { .private($0) } ?? .none)])
            status = cloudID == nil ? L.t("Stored on this device") : L.t("iCloud enabled · Changes sync when connected.")
        } catch where cloudID != nil {
            container = try ModelContainer(for: schema, configurations: [ModelConfiguration("Invoices", schema: schema, cloudKitDatabase: .none)])
            status = L.t("iCloud unavailable · Using local storage.")
        }
        return OpenedStorage(container: container, status: status, legacyStart: inMemory ? nil : LegacyTrialMarker.existingStart())
    }

    private init(startup: Startup, storage: OpenedStorage, scheduler: ReminderScheduler) throws {
        ephemeral = startup.inMemory
        let preferences = startup.preferences
        self.preferences = preferences
        let args = ProcessInfo.processInfo.arguments
        let isExisting = startup.hadEntitlement || storage.legacyStart != nil
        let firstEditionLaunch = preferences.object(forKey: "freeEdition.initialized") == nil
        let cutoff = preferences.object(forKey: "freeEdition.preservedHistoryThrough") as? Date
        preservedHistoryThrough = cutoff ?? (firstEditionLaunch && isExisting ? Date() : nil)
        let pendingWelcome = preferences.bool(forKey: "premiumWelcome.pending")
        welcomeEligible = !Launch.isFree && (!startup.inMemory || args.contains("-uitest-welcome"))
            && (!isExisting || pendingWelcome) && !preferences.bool(forKey: "premiumWelcome.presented")
            && !args.contains("-skip-welcome-paywall")
        container = storage.container
        self.scheduler = scheduler
        cloudStatus = storage.status
        context = ModelContext(container); context.autosaveEnabled = true
        let existing = try context.fetch(FetchDescriptor<Business>())
        let primaryID = preferences.string(forKey: "business.primary").flatMap(UUID.init(uuidString:))
        let primary = existing.first { $0.id == primaryID } ?? existing.first ?? Business()
        business = primary
        if existing.isEmpty { context.insert(primary) }
        primaryBusinessID = primary.id
        preferences.set(primary.id.uuidString, forKey: "business.primary")
        businesses = existing.isEmpty ? [primary] : existing
        entitlement = startup.entitlement
        if !startup.hadEntitlement, let legacyStart = storage.legacyStart {
            entitlement.proStartedAt = legacyStart
            entitlement.trialDays = Entitlement.legacyTrialDays
        } else if !Launch.isFree && entitlement.trialDays > 0 && entitlement.proStartedAt == nil {
            entitlement.proStartedAt = storage.legacyStart ?? Date()
        }
        if ephemeral && args.contains("-uitest-pro") { entitlement.purchasedPro = true }
        let activeID = preferences.string(forKey: "business.active").flatMap(UUID.init(uuidString:))
        if hasPro, let active = businesses.first(where: { $0.id == activeID }) { business = active }
        if !existing.isEmpty && !isExisting { welcomeEligible = false }
        try reload()
        if firstEditionLaunch && preservedHistoryThrough == nil && !documents.isEmpty { preservedHistoryThrough = Date() }
        preservedRestoredHistory = Set((preferences.stringArray(forKey: "freeEdition.restoredDocumentIDs") ?? []).compactMap(UUID.init(uuidString:)))
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-demo") }) && documents.isEmpty { Demo.seed(self); try reload() }
        now = Date()
        for d in documents where d.deletedAt.map({ now.timeIntervalSince($0) >= 30 * 86400 }) == true { context.delete(d) }
        try context.save(); try reload()
        if documents.isEmpty { selected = newDocument() }
        if args.contains("-estimates") { section = "estimates" }; if args.contains("-clients") { section = "clients" }
        if args.contains("-more") || args.contains("-reports") { section = "more" }
        if args.contains("-editor") || args.contains("-preview") { selected = documents.first { $0.number == "INV-0042" } }
        if !Launch.isFree && args.contains("-paywall") { selected = nil; paywallScope = .main }
        showMilestone = args.contains("-share-milestone"); showInvite = args.contains("-invite")
        if args.contains("-paid-toast"), let d = documents.first(where: { $0.number == "INV-0042" }) { markPaid(d) }
        scheduler.onOpen = { [weak self] id, kind in self?.openNotification(id, kind: kind) }
        if let pending = scheduler.pendingOpen { openNotification(pending.0, kind: pending.1); scheduler.pendingOpen = nil }
        purchases.onEntitlement = { [weak self] pro, trial in
            guard let self else { return }
            let previous = self.entitlement
            self.entitlement.restore(pro: pro, legacyDate: trial)
            guard self.entitlement != previous else { return }
            self.now = Date()
            if !self.hasPro { self.business = self.primaryBusiness }
            self.persistEntitlement(); self.updateSnapshot(); self.reschedule()
        }
        if welcomeEligible { preferences.set(true, forKey: "premiumWelcome.pending") }
        if firstEditionLaunch {
            if let preservedHistoryThrough { preferences.set(preservedHistoryThrough, forKey: "freeEdition.preservedHistoryThrough") }
            preferences.set(true, forKey: "freeEdition.initialized")
        }
        persistEntitlement(); updateSnapshot()
    }
    func reload() throws {
        businesses = try context.fetch(FetchDescriptor<Business>(sortBy: [SortDescriptor(\Business.name)]))
        documents = try context.fetch(FetchDescriptor<Document>(sortBy: [SortDescriptor(\Document.createdAt, order: .reverse)]))
        clients = try context.fetch(FetchDescriptor<Client>(sortBy: [SortDescriptor(\Client.lastUsed, order: .reverse)]))
        items = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\Item.lastUsed, order: .reverse)]))
        revision += 1
    }
    func save(requestNotifications: Bool = false) {
        do { try context.save(); try reload(); error = nil; now = Date(); updateSnapshot(); reschedule(request: requestNotifications) }
        catch { self.error = L.t("Could not save. Keep the app open and export a backup.") }
    }
    func persistEntitlement() { if let bytes = try? JSONEncoder().encode(entitlement) { preferences.set(bytes, forKey: "entitlement") } }
    @discardableResult func newDocument(kind: String = "invoice", owner: Business? = nil, scope: PremiumScope = .main) -> Document? {
        guard canAddDocument else { openPaywall(scope); return nil }
        let business = owner ?? (hasPro ? self.business : primaryBusiness)
        let s = business.settings
        let (number, next) = Numbering.next(prefix: kind == "invoice" ? s.invoicePrefix : s.estimatePrefix, start: kind == "invoice" ? s.nextInvoiceNumber : s.nextEstimateNumber, existing: Set(documents.map(\.number)))
        let d = Document(kind: kind, number: number); context.insert(d)
        d.businessID = business.id
        if kind == "invoice" { business.settings.nextInvoiceNumber = next } else { business.settings.nextEstimateNumber = next }
        d.title = kind == "invoice" ? s.invoiceTitle : s.estimateWord; d.currencyCode = s.currencyCode; d.terms = s.defaultTerms
        d.dueDate = Calendar.current.date(byAdding: .day, value: d.terms, to: Date())
        d.tax1 = s.defaultTax1; d.tax2 = s.defaultTax2; d.pricesIncludeTax = s.pricesIncludeTax; d.notes = s.defaultNotes; d.termsText = s.defaultTermsText
        d.lines = []; d.payments = []; d.attachments = []
        save(); return d
    }
    func pick(_ c: Client, for d: Document) {
        d.client = c; d.clientName = c.name; d.clientEmail = c.email; d.clientPhone = c.phone; d.clientAddress = c.address; c.lastUsed = Date()
        if let currency = c.currencyCode { d.currencyCode = currency }
        if let terms = c.defaultTerms { d.terms = terms; d.dueDate = Calendar.current.date(byAdding: .day, value: terms, to: d.issueDate) }
        if let tax = c.defaultTax { d.tax1 = tax }
        save()
    }
    func ensureClient(_ d: Document) {
        guard d.client == nil, !d.clientName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if let c = clients.first(where: { $0.name.caseInsensitiveCompare(d.clientName) == .orderedSame }) { d.client = c; return }
        guard canAddClient else { return }
        let c = Client(name: d.clientName); c.email = d.clientEmail; c.phone = d.clientPhone; c.address = d.clientAddress
        context.insert(c); d.client = c
    }
    func editClientName(_ name: String, for d: Document) {
        if d.client != nil && d.clientName != name {
            d.client = nil; d.clientEmail = ""; d.clientPhone = ""; d.clientAddress = ""
        }
        d.clientName = name
    }
    func appendLine(_ d: Document, item: Item? = nil) -> LineItem {
        let line = LineItem(name: item?.name ?? "", price: item?.unitPrice ?? 0)
        line.order = d.orderedLines.count; line.unit = item?.unit ?? "ea"; line.details = item?.details ?? ""; line.taxable = item?.taxable ?? true
        context.insert(line); var all = d.lines ?? []; all.append(line); d.lines = all; item?.lastUsed = Date(); save(); return line
    }
    @discardableResult func duplicate(_ source: Document, asInvoice: Bool = false, revision: Bool = false) -> Document? {
        let owner = business(for: source)
        guard let copy = newDocument(kind: asInvoice ? "invoice" : source.kind, owner: owner) else { return nil }
        let number = copy.number
        var record = DocumentRecord(source)
        record.businessID = owner.id
        record.id = copy.id; record.number = revision ? Numbering.revision(source.number, existing: Set(documents.map(\.number))) : number
        record.kind = asInvoice ? "invoice" : source.kind; record.title = asInvoice ? owner.settings.invoiceTitle : source.title
        record.status = "draft"; record.issueDate = Date(); record.dueDate = Calendar.current.date(byAdding: .day, value: source.terms, to: Date())
        record.createdAt = Date(); record.updatedAt = Date(); record.sentAt = nil; record.deletedAt = nil; record.payments = []
        record.clientSignature = nil; record.signedAt = nil; record.recurrence = "none"; record.recurrenceNext = nil; record.depositParentID = nil; record.linkedDocumentID = nil
        record.lines = record.lines.map { var l = $0; l.id = UUID(); return l }
        record.attachments = record.attachments.map { var a = $0; a.id = UUID(); return a }
        record.apply(to: copy, context: context, clients: clients); save(); return copy
    }
    func convert(_ source: Document) {
        if let linked = source.linkedDocumentID, let existing = documents.first(where: { $0.id == linked }) { selected = existing; return }
        guard let invoice = duplicate(source, asInvoice: true) else { return }
        source.status = "converted"; source.linkedDocumentID = invoice.id; invoice.linkedDocumentID = source.id; selected = invoice; save()
    }
    func depositInvoice(from source: Document, percent: Decimal? = nil, amount: Decimal? = nil, scope: PremiumScope = .main) -> Document? {
        let requested = Money.round(amount ?? source.totals.total * max(0, min(100, percent ?? 50)) / 100, currency: source.currencyCode)
        guard let d = newDocument(owner: business(for: source), scope: scope) else { return nil }
        d.client = source.client; d.clientName = source.clientName; d.clientEmail = source.clientEmail; d.clientAddress = source.clientAddress; d.currencyCode = source.currencyCode
        d.tax1Rate = 0; d.tax2Rate = 0; d.depositParentID = source.id; source.depositRequested = requested
        let line = appendLine(d); line.name = "Deposit for " + source.number; line.unitPrice = max(0, min(source.totals.balance, requested)); line.taxable = false
        save(); return d
    }
    func syncDepositPayments() {
        let sources = documents.filter { $0.depositParentID != nil && $0.deletedAt == nil }
        for parent in documents {
            let deposits = sources.filter { $0.depositParentID == parent.id }
            let sourceIDs = Set(deposits.flatMap { ($0.payments ?? []).map(\.id) })
            for payment in parent.payments ?? [] where payment.sourcePaymentID != nil && !sourceIDs.contains(payment.sourcePaymentID!) { context.delete(payment) }
            var list = (parent.payments ?? []).filter { $0.sourcePaymentID == nil || sourceIDs.contains($0.sourcePaymentID!) }
            for deposit in deposits {
                for payment in deposit.payments ?? [] {
                    let mirror = list.first(where: { $0.sourcePaymentID == payment.id }) ?? Payment()
                    if mirror.modelContext == nil { context.insert(mirror); list.append(mirror) }
                    mirror.sourcePaymentID = payment.id; mirror.date = payment.date; mirror.amount = payment.amount; mirror.method = payment.method; mirror.note = "Deposit received · " + deposit.number
                }
            }
            parent.payments = list
        }
    }
    func addPayment(_ d: Document, amount: Decimal, method: String, date: Date = Date(), note: String = "") {
        guard amount > 0 else { return }
        let p = Payment(amount: Money.round(amount, currency: d.currencyCode), method: method); p.date = date; p.note = note
        context.insert(p); var all = d.payments ?? []; all.append(p); d.payments = all
        business(for: d).settings.lastPaymentMethod = method; syncDepositPayments(); save(); progress()
    }
    func markPaid(_ d: Document) {
        let amount = d.totals.balance; guard amount > 0 else { return }
        let previousIDs = Set((d.payments ?? []).map(\.id))
        addPayment(d, amount: amount, method: business(for: d).settings.lastPaymentMethod)
        notify(L.f("Paid %@", Money.format(amount, currency: d.currencyCode))) { [weak self, weak d] in
            guard let self, let d else { return }
            for p in d.payments ?? [] where !previousIDs.contains(p.id) { self.context.delete(p) }
            d.payments = (d.payments ?? []).filter { previousIDs.contains($0.id) }; self.syncDepositPayments(); self.save()
        }
    }
    func sent(_ d: Document) {
        let old = d.status, oldDate = d.sentAt
        d.status = "sent"; d.sentAt = Date(); save(); progress()
        notify(L.t("Sent")) { [weak self, weak d] in guard let self, let d else { return }; d.status = old; d.sentAt = oldDate; self.save() }
    }
    func notify(_ value: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel(); toast = value; undoAction = undo
        toastTask = Task { try? await Task.sleep(nanoseconds: 4_000_000_000); guard !Task.isCancelled else { return }; toast = nil; undoAction = nil; milestone = nil }
    }
    func undoToast() { undoAction?(); undoAction = nil; toast = nil; milestone = nil; toastTask?.cancel() }
    func recordCompletedInvoice(_ document: Document) {
        guard !ephemeral, error == nil, document.kind == "invoice", document.deletedAt == nil,
              document.orderedLines.contains(where: { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return }
        var recorded = Set(preferences.stringArray(forKey: "review.completedInvoices") ?? [])
        guard recorded.insert(document.id.uuidString).inserted else { return }
        preferences.set(Array(recorded), forKey: "review.completedInvoices")
        CoreReview.shared.record()
    }

    func markReviewRequested() {
        shouldReview = false
        preferences.set(true, forKey: "reviewRequested")
    }

    func progress() {
        let paid = liveDocuments.filter { $0.kind == "invoice" && $0.computedStatus() == "paid" }.count
        if error == nil && ReviewGate.shouldRequest(paidCount: paid, alreadyRequested: preferences.bool(forKey: "reviewRequested")) { shouldReview = true }
        var receipts: [String: Decimal] = [:]
        for d in liveDocuments where d.kind == "invoice" { receipts[d.currencyCode, default: 0] += d.sortedPayments.filter { $0.sourcePaymentID == nil }.reduce(0) { $0 + $1.amount } }
        var seen = Set(preferences.stringArray(forKey: "milestones") ?? [])
        if let reached = Milestone.reached(sentCount: liveDocuments.filter { $0.kind == "invoice" && $0.sentAt != nil }.count, receivedByCurrency: receipts, seen: seen) { milestone = reached; seen.insert(reached); preferences.set(Array(seen), forKey: "milestones") }
    }
    func delete(_ d: Document) { d.deletedAt = Date(); syncDepositPayments(); save() }
    func openNotification(_ id: UUID, kind: String) {
        guard let d = liveDocuments.first(where: { $0.id == id }) else { return }
        if kind == "recurring", let next = d.recurrenceNext, Calendar.current.startOfDay(for: next) <= Calendar.current.startOfDay(for: Date()) {
            guard hasPro || recurringSampleID == id, let draft = duplicate(d) else { return }
            d.recurrenceNext = ReminderPlan.next(next, period: d.recurrence); selected = draft
            if !hasPro { preferences.removeObject(forKey: "premiumSamples.recurringDocument") }
            save()
        } else if kind == "reminder" { openDocument(d) { self.pendingReminder = d.id } }
        else { openDocument(d) }
    }
    func reschedule(request: Bool = false) {
        guard !ephemeral else { return }
        let values = liveDocuments.filter { $0.kind == "invoice" }.map { d in
            ReminderCandidate(id: d.id, number: d.number, client: d.clientName, due: d.dueDate,
                              unpaid: business(for: d).settings.remindersOn && d.status != "draft" && d.totals.balance > 0,
                              recurring: d.recurrence != "none" && (self.hasPro || self.recurringSampleID == d.id) ? d.recurrenceNext : nil)
        }
        let advanced = hasPro && (preferences.object(forKey: "reminders.advanced") as? Bool ?? true)
        let offsets = advanced ? [-3, 0, 3, 7] : [0]
        let enabled = businesses.contains { $0.settings.remindersOn } || values.contains { $0.recurring != nil }
        let sampleID = hasPro ? nil : reminderSampleID
        let premiumExpiry = !Launch.isFree && !entitlement.purchasedPro && hasPro ? entitlement.trialEnd : nil
        let recurringSample = hasPro ? nil : self.recurringSampleID
        Task {
            await scheduler.schedule(values, enabled: enabled, request: request, offsets: offsets, extraReminderID: sampleID,
                                     premiumExpiry: premiumExpiry, recurringSampleID: recurringSample)
            objectWillChange.send()
        }
    }
    func updateSnapshot() {
        guard !ephemeral else { return }
        let invoices = receivableDocuments.filter { $0.totals.balance > 0 }
        var balances: [String: Decimal] = [:]
        for d in invoices { balances[d.currencyCode, default: 0] += d.totals.balance }
        let freeInvoices = invoices.filter(shouldShowInFreeHistory)
        var freeBalances: [String: Decimal] = [:]
        for document in freeInvoices { freeBalances[document.currencyCode, default: 0] += document.totals.balance }
        var snapshot = WidgetSnapshot(); snapshot.entitlement = entitlement
        snapshot.freeBalances = freeBalances.keys.sorted().map { WidgetBalance(currency: $0, amount: Money.format(freeBalances[$0, default: 0], currency: $0)) }
        snapshot.freeOverdue = freeInvoices.filter { $0.computedStatus() == "overdue" }.count
        snapshot.balances = balances.keys.sorted().map { WidgetBalance(currency: $0, amount: Money.format(balances[$0, default: 0], currency: $0)) }
        snapshot.overdue = invoices.filter { $0.computedStatus() == "overdue" }.count
        snapshot.invoices = invoices.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }.prefix(3).map { WidgetInvoice(id: $0.id, name: $0.clientName, number: $0.number, amount: Money.format($0.totals.balance, currency: $0.currencyCode)) }
        if let url = WidgetSnapshot.url, let bytes = try? JSONEncoder().encode(snapshot) { try? bytes.write(to: url, options: .atomic); WidgetCenter.shared.reloadAllTimelines() }
    }
    var primaryBusiness: Business { businesses.first { $0.id == primaryBusinessID } ?? business }
    func business(for document: Document) -> Business {
        businesses.first { $0.id == document.businessID } ?? primaryBusiness
    }

    func createBusiness() {
        guard hasPro else { openPaywall(); return }
        let profile = Business()
        context.insert(profile)
        selectBusiness(profile)
        save()
    }

    func selectBusiness(_ profile: Business) {
        guard hasPro || profile.id == primaryBusinessID else { openPaywall(); return }
        business = profile
        preferences.set(profile.id.uuidString, forKey: "business.active")
    }

    var backup: BackupData {
        BackupData(business: BusinessRecord(primaryBusiness), clients: clients.map(ClientRecord.init),
                   items: items.map(ItemRecord.init), documents: documents.map(DocumentRecord.init),
                   additionalBusinesses: businesses.filter { $0.id != primaryBusiness.id }.map(BusinessRecord.init))
    }
    func restore(_ data: BackupData, replace: Bool) throws {
        selected = nil
        let primary = primaryBusiness
        try Backup.restore(data, context: context, replace: replace, primaryBusiness: primary)
        if replace {
            primaryBusinessID = primary.id
            preferences.set(primary.id.uuidString, forKey: "business.primary")
            selectBusiness(primary)
        }
        try reload()
        if replace { preservedRestoredHistory.removeAll() }
        preservedRestoredHistory.formUnion(data.documents.map(\.id))
        preferences.set(preservedRestoredHistory.map(\.uuidString), forKey: "freeEdition.restoredDocumentIDs")
        syncDepositPayments(); save()
    }
    func shouldShowInFreeHistory(_ document: Document) -> Bool {
        if preservedRestoredHistory.contains(document.id) { return true }
        if let preservedHistoryThrough, document.createdAt <= preservedHistoryThrough { return true }
        return FreeEdition.shows(issueDate: document.issueDate, at: now)
    }

    func openDocument(_ document: Document, onOpen: @escaping () -> Void = {}) {
        if hasPro || shouldShowInFreeHistory(document) {
            selected = document
            onOpen()
        } else {
            usePremium(.history) { sample in
                self.finishSample(.history, sample)
                self.selected = document
                onOpen()
            }
        }
    }

    func pdfBusiness(for document: Document) -> BusinessRecord { BusinessRecord(business(for: document)) }

    func pdfSample(for document: Document) -> PDFStyleSample {
        styleSampleDocumentID == document.id ? styleSample : PDFStyleSample()
    }

    func applyStyleSample(to document: Document?, feature: PremiumFeature? = nil, change: (inout PDFStyleSample) -> Void) {
        if let id = document?.id ?? selected?.id ?? currentBusinessDocuments.first?.id {
            if id != styleSampleDocumentID { styleSample = PDFStyleSample() }
            styleSampleDocumentID = id
            change(&styleSample)
            if let feature { finishSample(feature, true) }
        } else if feature != nil {
            error = L.t("Create a document before using this PDF option.")
        }
    }

    func startPurchases() async {
        if !Launch.isFree && (!ephemeral || ProcessInfo.processInfo.arguments.contains("-paywall")) {
            purchases.startObserving()
            await purchases.refresh()
        }
        if welcomeEligible {
            preferences.removeObject(forKey: "premiumWelcome.pending")
            if !hasPro && entitlement.trialDays == 0 {
                preferences.set(true, forKey: "premiumWelcome.presented")
                showWelcomePaywall = true
            }
        }
        welcomeEligible = false
    }

    func openPaywall(_ scope: PremiumScope = .main) { if !Launch.isFree { paywallScope = scope } }
    func usePremium(_ feature: PremiumFeature, scope: PremiumScope = .main, perform: @escaping (Bool) -> Void) {
        if hasPro { perform(false) }
        else if samples.hasUsed(feature) { openPaywall(scope) }
        else { premiumPrompt = PremiumPrompt(feature: feature, scope: scope, perform: perform) }
    }
    func finishSample(_ feature: PremiumFeature, _ sample: Bool) {
        if sample { samples.markUsed(feature) }
    }
    func enableReminderSample() -> Bool {
        let candidates = liveDocuments.filter { document in
            guard let due = document.dueDate, document.kind == "invoice", document.status != "draft",
                  document.totals.balance > 0, business(for: document).id == business.id,
                  let early = Calendar.current.date(byAdding: .day, value: -3, to: due),
                  let date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: early) else { return false }
            return date > now
        }
        guard let document = candidates.min(by: { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }) else { return false }
        business.settings.remindersOn = true
        preferences.set(document.id.uuidString, forKey: "premiumSamples.extraReminderDocument")
        save(requestNotifications: true)
        return error == nil
    }

    var recurringSampleID: UUID? { preferences.string(forKey: "premiumSamples.recurringDocument").flatMap(UUID.init(uuidString:)) }
    var reminderSampleID: UUID? { preferences.string(forKey: "premiumSamples.extraReminderDocument").flatMap(UUID.init(uuidString:)) }
}
