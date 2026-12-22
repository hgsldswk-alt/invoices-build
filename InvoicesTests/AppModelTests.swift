import XCTest
@testable import Invoices

@MainActor final class AppModelTests: XCTestCase {
    func testDepositAndConversion() throws {
        let m = try AppModel(inMemory: true)
        m.entitlement.purchasedPro = true
        let original = try XCTUnwrap(m.newDocument())
        original.clientName = "Client"; let line = m.appendLine(original); line.name = "Work"; line.unitPrice = 1000; original.tax1Rate = 0
        m.save(); let deposit = try XCTUnwrap(m.depositInvoice(from:original,percent:50))
        XCTAssertEqual(deposit.totals.total,500); XCTAssertEqual(deposit.orderedLines.first?.name,"Deposit for " + original.number)
        XCTAssertEqual(m.receivableDocuments.reduce(Decimal(0)) { $0 + $1.totals.balance },1000)
        m.addPayment(deposit,amount:500,method:"cash"); XCTAssertEqual(original.totals.balance,500)
        m.markPaid(original); XCTAssertEqual(original.computedStatus(),"paid"); m.undoToast(); XCTAssertEqual(original.totals.balance,500)
        let estimate = try XCTUnwrap(m.newDocument(kind:"estimate")); let quoteLine = m.appendLine(estimate); quoteLine.name = "Quote work"; quoteLine.unitPrice = 50
        m.convert(estimate); let invoice = try XCTUnwrap(m.selected)
        XCTAssertEqual(estimate.status,"converted"); XCTAssertEqual(invoice.linkedDocumentID,estimate.id); XCTAssertEqual(invoice.orderedLines.first?.name,"Quote work")
        let client = Client(name:"Previous client"); client.email = "previous@example.com"; m.context.insert(client); m.pick(client,for:original)
        let copy = try XCTUnwrap(m.duplicate(original))
        m.editClientName("New client",for:copy); XCTAssertNil(copy.client); XCTAssertEqual(copy.clientEmail,"")
        m.ensureClient(copy); XCTAssertEqual(copy.client?.name,"New client"); XCTAssertEqual(original.clientEmail,"previous@example.com")
    }
    func testFreeLimitIncludesEstimatesAndEveryDocumentCreationPath() throws {
        let model = try AppModel(inMemory: true)
        XCTAssertFalse(model.hasPro)
        let original = try XCTUnwrap(model.selected)
        let estimate = try XCTUnwrap(model.newDocument(kind: "estimate"))
        for _ in 0..<3 { XCTAssertNotNil(model.newDocument()) }
        XCTAssertEqual(model.liveDocuments.count, 5)
        let next = model.business.settings.nextInvoiceNumber
        XCTAssertNil(model.newDocument())
        XCTAssertNil(model.duplicate(original))
        XCTAssertNil(model.depositInvoice(from: original, amount: 20))
        model.convert(estimate)
        XCTAssertEqual(estimate.status, "draft")
        XCTAssertNil(estimate.linkedDocumentID)
        XCTAssertEqual(model.business.settings.nextInvoiceNumber, next)
        XCTAssertEqual(model.paywallScope, .main)

        original.notes = "Editable"
        model.save()
        XCTAssertEqual(model.liveDocuments.first { $0.id == original.id }?.notes, "Editable")
        model.entitlement.purchasedPro = true
        XCTAssertNotNil(model.newDocument())

        model.entitlement.purchasedPro = false
        XCTAssertNil(model.newDocument())
        XCTAssertEqual(model.liveDocuments.count, 6)
    }

    func testProfilesKeepDocumentIdentityAndRoundTripInBackup() throws {
        let model = try AppModel(inMemory: true)
        let original = try XCTUnwrap(model.selected)
        let primaryID = model.business.id
        model.createBusiness()
        XCTAssertEqual(model.businesses.count, 1)
        model.entitlement.purchasedPro = true
        model.createBusiness()
        let second = model.business.id
        XCTAssertNotEqual(primaryID, second)
        let new = try XCTUnwrap(model.newDocument())
        XCTAssertEqual(model.business(for: original).id, primaryID)
        XCTAssertEqual(model.business(for: new).id, second)
        let restored = try Backup.preview(Backup.export(model.backup))
        XCTAssertEqual(restored.additionalBusinesses?.map(\.id), [second])
        XCTAssertTrue(restored.documents.contains { $0.businessID == second })
    }

    func testUndoSnapshotKeepsExistingLineIdentity() throws {
        let model = try AppModel(inMemory: true), document = try XCTUnwrap(model.newDocument())
        let line = model.appendLine(document); line.name = "Original"
        let saved = DocumentRecord(document)
        line.name = "Changed"; saved.apply(to: document, context: model.context, clients: model.clients)
        XCTAssertTrue(document.orderedLines.first === line)
        XCTAssertEqual(line.name,"Original")
    }
}
