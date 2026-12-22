import Foundation

@MainActor enum Demo {
    static func seed(_ m: AppModel) {
        let uk = ProcessInfo.processInfo.arguments.contains("-demo-uk")
        let de = ProcessInfo.processInfo.arguments.contains("-demo-de")
        let it = ProcessInfo.processInfo.arguments.contains("-demo-it")
        let eu = de || it
        let b = m.business
        b.name = "Harbor Tile Co."; b.email = "hello@harbortile.co"; b.phone = "512 555 0142"; b.address = "214 Bay St, Austin TX 78701"
        b.settings.currencyCode = uk ? "GBP" : "USD"; b.settings.paperSize = uk ? "a4" : "letter"
        b.settings.defaultTax1 = Tax(name: uk ? "VAT" : "Sales tax", rate: uk ? 20 : Decimal(string: "8.25")!)
        b.settings.estimateWord = uk ? "Quote" : "Estimate"; b.settings.defaultTerms = 14
        b.settings.payInstructions = "Or bank transfer · Acct 0123 4567 · Routing 111000025"
        var link = PayLink(); link.title = "Pay online"; link.url = "https:" + "//paypal.me/harbortile"; b.settings.payLinks = [link]
        var names = ["Harper Renovations","Maya Whitfield","Oak & Copper Café","Daniel Lee","Greenline Storage"]
        var itemNames = ["Kitchen tiling — labour","Porcelain tile 60×60","Grout & adhesive","Surface preparation","Tile removal","Site visit"]
        var units = ["hr", "sq ft", "ea"]; var clientCity = "Austin TX"; var firstStreet = "88 Cedar Ln, "; var lineName = "Tile installation"
        if de {
            b.name = "Fliesen Brandt"; b.email = "info@fliesen-brandt.de"; b.phone = "030 1234567"; b.address = "Lindenstraße 12, 10969 Berlin"
            b.settings.currencyCode = "EUR"; b.settings.paperSize = "a4"; b.settings.defaultTax1 = Tax(name: "USt.", rate: 19)
            b.settings.estimateWord = "Angebot"
            b.settings.payInstructions = "Bitte überweisen an IBAN DE00 1234 5678 9012 3456 78"; b.settings.payLinks = []
            names = ["Schneider Bau GmbH","Anna Hoffmann","Café Kupferkessel","Jonas Becker","Lager Grünfeld"]
            itemNames = ["Fliesenverlegung Küche","Feinsteinzeug 60×60","Fliesenkleber & Fugenmasse","Untergrund vorbereiten","Altbelag entfernen","Anfahrt"]
            units = ["Std.", "m²", "Stk."]; clientCity = "Berlin"; firstStreet = "Gneisenaustraße 4, 10961 "; lineName = "Fliesenarbeiten"
        }
        if it {
            b.name = "Piastrelle Moretti"; b.email = "info@piastrellemoretti.it"; b.phone = "02 1234 5678"; b.address = "Via Solferino 12, 20121 Milano"
            b.settings.currencyCode = "EUR"; b.settings.paperSize = "a4"; b.settings.defaultTax1 = Tax(name: "IVA", rate: 22)
            b.settings.estimateWord = "Preventivo"
            b.settings.payInstructions = "Bonifico su IBAN IT00 X012 3456 7890 1234 5678 901"; b.settings.payLinks = []
            names = ["Edil Rossi Srl","Giulia Bianchi","Caffè del Corso","Marco Ferrari","Magazzino Verdi"]
            itemNames = ["Posa piastrelle cucina","Gres porcellanato 60×60","Colla e stucco","Preparazione del fondo","Rimozione vecchio pavimento","Sopralluogo"]
            units = ["ore", "m²", "pz"]; clientCity = "Milano"; firstStreet = "Corso Buenos Aires 4, 20124 "; lineName = "Lavori di piastrellatura"
        }
        var clients: [Client] = []
        for (i,name) in names.enumerated() {
            let c = Client(name: name); c.email = "client\(i + 1)@example.com"; c.address = i == 0 ? firstStreet + clientCity : clientCity
            m.context.insert(c); clients.append(c)
        }
        let prices = ["60","24","64","45","120","75"]
        for i in 0..<6 { let item = Item(name: itemNames[i], price: Decimal(string: prices[i])!, unit: units[min(i, 2)]); m.context.insert(item) }
        let today = Calendar.current.startOfDay(for: Date())
        func days(_ count: Int) -> Date { Calendar.current.date(byAdding: .day, value: count, to: today)! }
        func document(_ n: String, client: Int, age: Int, status: String, price: Decimal, kind: String = "invoice") -> Document {
            let d = Document(kind: kind, number: n); m.context.insert(d)
            d.title = kind == "estimate" ? b.settings.estimateWord : (de ? "Rechnung" : it ? "Fattura" : "Invoice"); d.client = clients[client]; d.clientName = clients[client].name; d.clientEmail = clients[client].email; d.clientAddress = clients[client].address
            d.issueDate = days(-age); d.createdAt = days(-age); d.updatedAt = d.createdAt; d.dueDate = days(14-age); d.terms = 14; d.currencyCode = b.settings.currencyCode; d.status = status
            d.sentAt = status == "draft" ? nil : d.issueDate; d.lines = []; d.payments = []; d.attachments = []
            if eu { d.tax1 = b.settings.defaultTax1 }
            if price > 0 { let l = LineItem(name: lineName, price: price); if eu { l.unit = units[2] }; m.context.insert(l); d.lines = [l] }
            return d
        }
        let main = document("INV-0042", client: 0, age: 1, status: "sent", price: 0)
        let l1 = LineItem(name: itemNames[0], price: 60, quantity: 24); l1.unit = units[0]
        let l2 = LineItem(name: itemNames[1], price: 24, quantity: 34); l2.unit = units[1]; l2.order = 1
        let l3 = LineItem(name: itemNames[2], price: 64); l3.order = 2; if eu { l3.unit = units[2] }
        for l in [l1,l2,l3] { m.context.insert(l) }; main.lines = [l1,l2,l3]
        main.tax1 = b.settings.defaultTax1; main.discountValue = 5
        let deposit = Payment(amount: 500, method: "bankTransfer"); deposit.note = de ? "Anzahlung erhalten" : it ? "Acconto ricevuto" : "Deposit received"; deposit.date = days(-1); m.context.insert(deposit); main.payments = [deposit]
        let partial = document("INV-0041", client: 1, age: 2, status: "sent", price: 1280)
        let p = Payment(amount: 640); p.date = days(-1); m.context.insert(p); partial.payments = [p]
        _ = document("INV-0040", client: 2, age: 4, status: "draft", price: Decimal(string: "873.67")!)
        let overdue = document("INV-0037", client: 3, age: 23, status: "sent", price: 860); overdue.dueDate = days(-9)
        let paid = document("INV-0036", client: 4, age: 27, status: "sent", price: 1925)
        let paidPayment = Payment(amount: 1925); paidPayment.date = days(-3); m.context.insert(paidPayment); paid.payments = [paidPayment]
        _ = document("EST-0012", client: 0, age: 2, status: "sent", price: 2400, kind: "estimate")
        _ = document("EST-0011", client: 2, age: 9, status: "accepted", price: 780, kind: "estimate")
        b.settings.nextInvoiceNumber = 43; b.settings.nextEstimateNumber = 13
        try? m.context.save()
    }
}
