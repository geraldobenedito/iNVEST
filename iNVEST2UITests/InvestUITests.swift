import XCTest
final class InvestUITests: XCTestCase {
    override func setUpWithError() throws {continueAfterFailure=false}
    @MainActor private func launch(demo:Bool=true, reset:Bool=false, family:Bool=false, arguments: [String] = [])->XCUIApplication {
        let app=XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--disable-market-network"]
            + (demo ? ["--demo"] : []) + (reset ? ["--reset-ui-data"] : []) + (family ? ["--family-demo"] : []) + arguments
        app.launch()
        return app
    }
    @MainActor private func tab(_ name:String,_ app:XCUIApplication) {
        let button=app.tabBars.buttons[name]
        if button.waitForExistence(timeout:3) {button.tap()} else {app.buttons[name].firstMatch.tap()}
    }
    @MainActor private func reveal(_ e:XCUIElement,_ app:XCUIApplication) {
        for _ in 0..<12 {if e.isHittable{return};app.swipeUp()}
        XCTAssertTrue(e.isHittable)
    }
    @MainActor private func fill(_ e:XCUIElement,_ text:String) {e.tap();e.typeText(text)}
    @MainActor func testCaptureAppStoreScreens() {
        let app = launch()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout: 8))
        capture("01-patrimonio")
        tab("Renda", app)
        XCTAssertTrue(app.buttons["Registrar renda ou custo"].waitForExistence(timeout: 5))
        capture("02-renda")
        tab("Plano", app)
        let configure = app.buttons["Configurar meu plano"]
        reveal(configure, app)
        configure.tap()
        XCTAssertTrue(app.buttons["Calcular renda desejada"].waitForExistence(timeout: 5))
        capture("03-plano")
        tab("Patrimônio", app)
        let portfolio = app.buttons["Carteira de investimentos"]
        reveal(portfolio, app)
        portfolio.tap()
        XCTAssertTrue(app.navigationBars["Carteira"].waitForExistence(timeout: 5))
        capture("04-carteira")
    }
    @MainActor func testHomeAndFiveDestinationsWork() {
        let app=launch();XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout:5))
        tab("Patrimônio",app);XCTAssertTrue(app.staticTexts["Meu patrimônio líquido"].waitForExistence(timeout:3))
        tab("Plano",app);XCTAssertTrue(app.navigationBars["Meu plano"].waitForExistence(timeout:3))
        tab("Renda",app);XCTAssertTrue(app.navigationBars["Renda"].waitForExistence(timeout:3))
        tab("Radar",app);XCTAssertTrue(app.navigationBars["Radar"].waitForExistence(timeout:3))
        app.buttons["Mercado e indicadores"].tap();XCTAssertTrue(app.navigationBars["Mercado"].waitForExistence(timeout:3))
    }
    @MainActor func testFutureIncomeWizardAndCalendarAreReachable() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout: 10))
        tab("Plano", app)
        let simulator = app.buttons["open-future-income"]
        XCTAssertTrue(simulator.waitForExistence(timeout: 6))
        reveal(simulator, app)
        simulator.tap()
        XCTAssertTrue(app.navigationBars["Simular renda futura"].waitForExistence(timeout: 5))
        let next = app.buttons["Continuar"]
        XCTAssertFalse(next.isEnabled)
        let capital = app.textFields["Quanto pretende ter investido"]
        fill(capital, "1000000")
        next.tap()

        let step = app.staticTexts["future-income-step"]
        XCTAssertTrue(step.label.contains("Distribuição"))
        XCTAssertFalse(next.isEnabled)
        XCTAssertFalse(app.buttons["Carregar exemplo do Excel"].exists)
        app.buttons["Começar com um grupo"].tap()
        XCTAssertTrue(app.navigationBars["Adicionar grupo"].waitForExistence(timeout: 5))
        app.buttons["Salvar"].tap()
        XCTAssertTrue(app.buttons["Meu investimento"].waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(step.label.contains("Como o dinheiro chega"))
        XCTAssertFalse(app.textFields["Quanto espera receber por mês?"].exists)

        app.buttons["Voltar"].tap()
        XCTAssertTrue(step.label.contains("Distribuição"))
        XCTAssertTrue(next.isEnabled)
        next.tap()
        app.buttons["Meu investimento"].tap()
        app.buttons["Receber pagamentos"].tap()
        XCTAssertFalse(app.buttons["Parcelas do Tesouro RendA+"].exists)
        fill(app.textFields["Quanto espera receber por mês?"], "50000")
        app.buttons["Salvar"].tap()
        XCTAssertTrue(app.buttons["Meu investimento"].waitForExistence(timeout: 5))
        app.buttons["Ver resultado"].tap()
        let amount = app.staticTexts["future-income-result"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        XCTAssertTrue(amount.label.contains("500,00"))
        XCTAssertTrue(step.label.contains("Resultado"))

        tab("Renda", app)
        let calendar = app.buttons["Calendário de pagamentos"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.tap()
        XCTAssertTrue(app.navigationBars["Calendário de renda"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Próximos 90 dias"].waitForExistence(timeout: 5))
    }

    @MainActor func testSimulatorCanFillIncomeFromPortfolioHistory() {
        let app = launch(reset: true, arguments: ["--simulator-payment-history"])
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout: 10))
        tab("Plano", app)
        let simulator = app.buttons["open-future-income"]
        reveal(simulator, app)
        simulator.tap()
        fill(app.textFields["Quanto pretende ter investido"], "1000000")
        app.buttons["Continuar"].tap()
        app.buttons["Usar a divisão da minha carteira"].tap()
        app.buttons["Continuar"].tap()
        let group = app.buttons["Ações Brasil"]
        reveal(group, app)
        group.tap()
        app.buttons["Receber pagamentos"].tap()
        let apply = app.buttons["use-income-history"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        reveal(apply, app)
        apply.tap()
        let amount = app.textFields["Quanto espera receber por mês?"]
        XCTAssertTrue((amount.value as? String)?.contains("15,83") == true)
        app.buttons["Salvar"].tap()
        app.buttons["Ver resultado"].tap()
        XCTAssertTrue(app.staticTexts["future-income-result"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["future-income-result"].label.contains("15,83"))
    }

    @MainActor func testEmergencyReservePersistsWithoutChangingWealth() {
        let app = launch(reset: true)
        let netWorth = app.staticTexts["home-net-worth"]
        XCTAssertTrue(netWorth.waitForExistence(timeout: 10))
        let original = netWorth.label

        tab("Plano", app)
        let reserve = app.buttons["Reserva de emergência"]
        reveal(reserve, app)
        reserve.tap()
        let expense = app.textFields["Despesas essenciais por mês"]
        XCTAssertTrue(expense.waitForExistence(timeout: 6))
        fill(expense, "800000")
        let save = app.buttons["Salvar reserva"]
        reveal(save, app)
        save.tap()

        reveal(reserve, app)
        reserve.tap()
        XCTAssertTrue(expense.waitForExistence(timeout: 6))
        XCTAssertTrue((expense.value as? String)?.contains("8.000,00") == true)
        tab("Início", app)
        XCTAssertTrue(netWorth.waitForExistence(timeout: 6))
        XCTAssertEqual(netWorth.label, original)
    }

    @MainActor func testWealthReportPreviewsAndSharesPDF() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + [
            "--ui-testing", "--demo", "--plan-demo", "--disable-market-network"
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout: 12))
        tab("Patrimônio", app)
        let export = app.buttons["wealth-export-pdf"]
        XCTAssertTrue(export.waitForExistence(timeout: 6))
        reveal(export, app)
        export.tap()
        let generate = app.buttons["financial-report-generate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.tap()

        let share = app.buttons["financial-report-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 12))
        XCTAssertTrue(app.navigationBars["Relatório em PDF"].exists)
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Relatório em PDF · Prévia"
        preview.lifetime = .keepAlways
        add(preview)

        share.tap()
        let saveToFiles = app.descendants(matching: .any).matching(
            NSPredicate(format: "label IN %@", ["Save to Files", "Salvar em Arquivos"])
        ).firstMatch
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 10))
    }

    @MainActor func testWealthOverviewShowsComponentsAndOpensTheScopedAssetType() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--family-demo", "--income-types-demo", "--disable-market-network"]
        app.launch()
        tab("Patrimônio", app)
        let total = app.staticTexts["wealth-net-worth"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Dívidas a descontar"].exists)
        XCTAssertTrue(app.staticTexts["Caixa confirmado"].exists)
        let overview = XCTAttachment(screenshot: app.screenshot())
        overview.name = "Patrimônio · visão geral"
        overview.lifetime = .keepAlways
        add(overview)

        let properties = app.buttons["wealth-kind-properties"]
        reveal(properties, app)
        XCTAssertTrue((properties.value as? String)?.contains("500.000,00") == true)
        let composition = XCTAttachment(screenshot: app.screenshot())
        composition.name = "Patrimônio · composição"
        composition.lifetime = .keepAlways
        add(composition)

        app.buttons["Família"].tap()
        app.buttons["Bruno"].tap()
        let scoped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "200.000,00"), object: properties)
        XCTAssertEqual(XCTWaiter.wait(for: [scoped], timeout: 5), .completed)
        reveal(properties, app)
        properties.tap()
        XCTAssertTrue(app.navigationBars["Bens e renda"].waitForExistence(timeout: 5))
        let filteredTotal = app.staticTexts["income-assets-total"]
        XCTAssertTrue(filteredTotal.waitForExistence(timeout: 5))
        XCTAssertTrue(filteredTotal.label.contains("200.000,00"))
        XCTAssertFalse(app.buttons["income-group-stocks"].exists)
        let apartment = app.staticTexts["Apartamento Exemplo"]
        reveal(apartment, app)
    }

    @MainActor func testWealthOverviewHidesFinancialValuesWhenPrivacyIsOn() {
        let app = launch()
        tab("Patrimônio", app)
        let total = app.staticTexts["wealth-net-worth"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        let privacy = app.buttons["wealth-privacy-button"]
        privacy.tap()
        XCTAssertFalse(total.exists)
        let properties = app.buttons["wealth-kind-properties"]
        reveal(properties, app)
        XCTAssertEqual(properties.value as? String, "Valores ocultos")
    }

    @MainActor func testEvolutionSeparatesCurrentNetWorthFromInvestmentHistory() {
        func openEvolution(_ app: XCUIApplication) {
            tab("Patrimônio", app)
            let evolution = app.buttons["Evolução e indicadores"]
            reveal(evolution, app)
            evolution.tap()
        }
        let previous = launch(reset: true, family: true, arguments: ["--wealth-history-previous-day"])
        XCTAssertTrue(previous.staticTexts["home-net-worth"].waitForExistence(timeout: 5))
        openEvolution(previous)
        XCTAssertTrue(previous.staticTexts["A linha aparece quando houver registros em duas datas."].waitForExistence(timeout: 5))
        previous.terminate()

        let app = launch(family: true)
        let home = app.staticTexts["home-net-worth"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        let homeNetWorth = home.label

        openEvolution(app)

        let netWorth = app.staticTexts["portfolio-current-total"]
        XCTAssertTrue(netWorth.waitForExistence(timeout: 5))
        XCTAssertEqual(netWorth.label, homeNetWorth)
        XCTAssertTrue(app.staticTexts["Patrimônio líquido da família"].exists)
        let investments = app.staticTexts["portfolio-financial-total"]
        XCTAssertTrue(investments.exists)
        XCTAssertNotEqual(investments.label, netWorth.label)
        XCTAssertTrue(app.staticTexts["Histórico do patrimônio líquido"].exists)
        XCTAssertTrue(app.staticTexts["2 registros"].waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Investimentos"].tap()
        XCTAssertTrue(app.staticTexts["Histórico dos investimentos"].exists)
        XCTAssertTrue(app.staticTexts["Importe um extrato de posição para começar o histórico."].exists)
        app.segmentedControls.buttons["Patrimônio"].tap()
        app.buttons["Ocultar valores"].tap()
        XCTAssertEqual(netWorth.label, "••••••")
        XCTAssertFalse(investments.exists)
        app.buttons["Mostrar valores"].tap()
        app.buttons["Família"].tap()
        app.buttons["Bruno"].tap()
        XCTAssertTrue(app.staticTexts["Patrimônio líquido de Bruno"].waitForExistence(timeout: 5))
        tab("Início", app)
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        let personalNetWorth = home.label
        XCTAssertNotEqual(homeNetWorth, personalNetWorth)
        tab("Patrimônio", app)
        XCTAssertTrue(netWorth.waitForExistence(timeout: 5))
        XCTAssertEqual(netWorth.label, personalNetWorth)
    }
    @MainActor func testHomePrivacyHidesAndRestoresFinancialValues() {
        let app = launch()
        let netWorth = app.staticTexts["home-net-worth"]
        let income = app.staticTexts["home-recurring-income"]
        XCTAssertTrue(netWorth.waitForExistence(timeout: 5))
        XCTAssertTrue(income.exists)
        let toggle = app.buttons["home-privacy-button"]
        toggle.tap()
        XCTAssertFalse(netWorth.exists)
        XCTAssertFalse(income.exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Início com valores ocultos"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        toggle.tap()
        XCTAssertTrue(netWorth.exists)
        XCTAssertTrue(income.exists)
    }

    @MainActor func testContextualButtonsKeepCompactIconsAndSeparateChartRows() {
        let app=launch()
        let privacy=app.buttons["home-privacy-button"]
        XCTAssertTrue(privacy.waitForExistence(timeout:5))
        XCTAssertEqual(privacy.frame.width,44,accuracy:2)
        let shortcut=app.buttons["home-income-assets-button"];reveal(shortcut,app)
        XCTAssertEqual(shortcut.frame.width,44,accuracy:2)
        XCTAssertEqual(shortcut.frame.height,44,accuracy:2)
        let homeShot=XCTAttachment(screenshot:app.screenshot());homeShot.name="Início · atalho compacto";homeShot.lifetime = .keepAlways;add(homeShot)
        shortcut.tap()
        XCTAssertTrue(app.navigationBars["Bens e renda"].waitForExistence(timeout:3))
        app.terminate()
        let types=openIncomeTypes()
        let stocks=types.buttons["income-type-stocks"],fiis=types.buttons["income-type-fiis"]
        reveal(stocks,types);reveal(fiis,types)
        XCTAssertGreaterThanOrEqual(stocks.frame.height,44)
        XCTAssertGreaterThanOrEqual(fiis.frame.minY-stocks.frame.maxY,7)
        let chartShot=XCTAttachment(screenshot:types.screenshot());chartShot.name="Categorias · linhas separadas";chartShot.lifetime = .keepAlways;add(chartShot)
        fiis.tap();XCTAssertTrue(types.buttons["income-group-fiis"].waitForExistence(timeout:3))
    }
    @MainActor func testIncomeRentalsCanBeHiddenAndOpenTheLeaseEditor() {
        let app = launch()
        tab("Renda", app)
        let rentals = app.switches["income-show-rentals"]
        reveal(rentals, app)
        if rentals.value as? String == "0" { rentals.tap() }
        let property = app.staticTexts["Apartamento Exemplo"]
        XCTAssertTrue(property.waitForExistence(timeout: 3))
        rentals.tap()
        XCTAssertFalse(property.exists)
        rentals.tap()
        let editor = app.buttons["Ver cadastro do imóvel"].firstMatch
        reveal(editor, app)
        editor.tap()
        let start = app.buttons["Informar início da locação"]
        reveal(start, app)
        start.tap()
        XCTAssertTrue(app.descendants(matching: .any)["property-lease-start"].firstMatch.waitForExistence(timeout: 3))
        let fixedTerm = app.switches["Vigência com data de término"]
        reveal(fixedTerm, app)
        XCTAssertTrue(fixedTerm.exists)
    }

    @MainActor func testHidingRentRemovesConfirmedRentFromBothChartPeriods() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--disable-market-network", "--income-only-rent-demo"]
        app.launch()
        tab("Renda", app)
        let toggle = app.switches["income-show-rentals"]
        reveal(toggle, app)
        if toggle.value as? String == "0" { toggle.tap() }
        let chart = app.descendants(matching: .any)["income-history-chart"].firstMatch
        let empty = app.staticTexts["Ainda não há valores para este período."]
        XCTAssertTrue(chart.waitForExistence(timeout: 4))
        toggle.tap()
        XCTAssertTrue(empty.waitForExistence(timeout: 4))
        XCTAssertFalse(chart.exists)
        app.segmentedControls["income-history-period"].buttons["Ano a ano"].tap()
        XCTAssertTrue(empty.exists)
        XCTAssertFalse(chart.exists)
        toggle.tap()
        XCTAssertTrue(chart.waitForExistence(timeout: 4))
    }

    @MainActor func testRentalToggleChangesChartAndMonthlyBreakdown() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--disable-market-network", "--income-lease-history-demo"]
        app.launch()
        tab("Renda", app)
        let rentals = app.switches["income-show-rentals"]
        reveal(rentals, app)
        if rentals.value as? String == "1" { rentals.tap() }
        let legend = app.staticTexts["Aluguel estimado"]
        XCTAssertFalse(legend.exists)
        rentals.tap()
        XCTAssertTrue(legend.waitForExistence(timeout: 4))
        let period = app.segmentedControls["income-history-period"]
        period.buttons["Ano a ano"].tap()
        XCTAssertTrue(legend.exists)
        let year = Calendar.current.component(.year, from: Date())
        let month = Calendar.current.component(.month, from: Date())
        let row = app.buttons["income-month-\(year)-\(month)"]
        reveal(row, app)
        row.tap()
        let rentalSection = app.staticTexts["Aluguéis de imóveis"]
        reveal(rentalSection, app)
        XCTAssertTrue(rentalSection.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Aluguel estimado:")).firstMatch.exists)
    }

    @MainActor func testIncomeHistorySwitchesBetweenMonthsAndYears() {
        let app = launch()
        tab("Renda", app)
        XCTAssertTrue(app.staticTexts["income-current-month"].waitForExistence(timeout: 5))
        let history = app.segmentedControls["income-history-period"]
        reveal(history, app)
        XCTAssertTrue(history.buttons["Últimos 12 meses"].isSelected)
        history.buttons["Ano a ano"].tap()
        XCTAssertTrue(history.buttons["Ano a ano"].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["income-history-chart"].firstMatch.exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Evolução anual da renda líquida"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor func testIncomeButtonsAndMonthRowsAreClearlyActionable() {
        let app=launch();tab("Renda",app)
        let entry=app.buttons["Registrar renda ou custo"];XCTAssertTrue(entry.waitForExistence(timeout:3))
        let year=Calendar.current.component(.year,from:Date()),month=Calendar.current.component(.month,from:Date())
        let row=app.buttons["income-month-\(year)-\(month)"];reveal(row,app)
        XCTAssertGreaterThanOrEqual(row.frame.height,44);XCTAssertGreaterThan(row.frame.width,300)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Renda · botões e meses alinhados";shot.lifetime = .keepAlways;add(shot)
        row.tap();XCTAssertTrue(app.staticTexts["Itens recebidos ou pagos"].waitForExistence(timeout:3))
    }
    @MainActor func testPropertyPersistsWithoutChangingFinancialHoldings() {
        let app=launch(demo:false,reset:true);tab("Patrimônio",app)
        let addProperty=app.buttons["Adicionar imóvel ou lote"];reveal(addProperty,app);addProperty.tap()
        fill(app.textFields["Identificação"],"Lote de teste")
        let value=app.textFields["Valor estimado do imóvel inteiro"];fill(value,"50000000")
        let save=app.buttons["Salvar"];reveal(save,app);save.tap()
        let savedProperty = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lote de teste")).firstMatch
        reveal(savedProperty, app)
        app.terminate();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--disable-market-network"];app.launch();tab("Patrimônio",app)
        reveal(savedProperty, app)
        XCTAssertTrue(savedProperty.exists)
    }
    @MainActor func testProjectionRequiresExplicitConfirmation() {
        let app=launch();tab("Plano",app)
        app.buttons["Configurar meu plano"].tap()
        for _ in 0..<2 {app.buttons["Continuar"].tap()}
        let confirmation=app.switches["Entendi e confirmei estas hipóteses"];reveal(confirmation,app)
        XCTAssertEqual(confirmation.value as? String,"0")
        confirmation.switches.firstMatch.exists ? confirmation.switches.firstMatch.tap() : confirmation.tap()
        app.buttons["Continuar"].tap()
        let result=app.staticTexts["Capital necessário na data escolhida"];reveal(result,app);XCTAssertTrue(result.exists)
    }
    @MainActor func testImportAndPriceAverageRemainReachable() {
        let app=launch();app.buttons["Importar movimentação"].tap();XCTAssertTrue(app.buttons["Selecionar extrato"].waitForExistence(timeout:3));app.buttons["Fechar"].tap()
        tab("Patrimônio",app);app.buttons["Carteira de investimentos"].tap()
        app.buttons.containing(.staticText,identifier:"AÇÃO EXEMPLO").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Investimento"].waitForExistence(timeout:5))
        let cost=app.descendants(matching:.any).matching(identifier:"Preço médio e conciliação").firstMatch;reveal(cost,app);cost.tap()
        XCTAssertTrue(app.staticTexts["Preço médio indisponível"].waitForExistence(timeout:3))
    }
    @MainActor func testBrokerPickerAndUBSIdentityGate() {
        let app=launch();app.buttons["Importar movimentação"].tap()
        XCTAssertTrue(app.navigationBars["Importar investimentos"].waitForExistence(timeout:3))
        app.buttons["import-provider"].tap();app.buttons["XP Investimentos"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","Posição Detalhada")).firstMatch.exists)
        app.buttons["import-provider"].tap();app.buttons["UBS"].tap()
        let select=app.buttons["Selecionar extrato"]
        XCTAssertFalse(select.isEnabled)
        let ticker=app.textFields["import-ubs-symbol"];reveal(ticker,app);fill(ticker,"ACN")
        let account=app.textFields["import-ubs-account"];reveal(account,app);fill(account,"UBS teste")
        app.swipeUp();reveal(select,app);XCTAssertTrue(select.isEnabled)
        let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name="Importação UBS · identificação";attachment.lifetime = .keepAlways;add(attachment)
    }
    @MainActor private func openGroupedImport(family:Bool=false)->XCUIApplication {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--import-review-demo","--disable-market-network"]+(family ? ["--family-demo"]:[]);app.launch()
        app.buttons["Importar movimentação"].tap()
        if family {let owner=app.buttons["import-owner"];XCTAssertTrue(owner.waitForExistence(timeout:3));owner.tap();app.buttons["Ana"].tap()}
        XCTAssertTrue(app.buttons["import-confirm"].waitForExistence(timeout:5));return app
    }
    @MainActor func testGroupedImportNeedsNoManualLinksAndGroupControlsRespond() {
        let app=openGroupedImport()
        XCTAssertEqual(app.staticTexts["import-selection-count"].label,"54 posições · 0 remoções")
        XCTAssertTrue(app.buttons["import-confirm"].isEnabled)
        XCTAssertFalse(app.buttons["Selecione para continuar"].exists)
        app.buttons["import-expand-updated"].tap()
        let group=app.buttons["import-select-updated"];reveal(group,app);group.tap()
        XCTAssertEqual(app.staticTexts["import-selection-count"].label,"4 posições · 0 remoções")
        group.tap();XCTAssertEqual(app.staticTexts["import-selection-count"].label,"54 posições · 0 remoções")
        app.buttons["import-expand-updated"].tap()
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Importação agrupada · sugestões automáticas";shot.lifetime = .keepAlways;add(shot)
        app.buttons["import-confirm"].tap();XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:8))
        tab("Patrimônio", app)
        let evolution = app.buttons["Evolução e indicadores"]
        reveal(evolution, app)
        evolution.tap()
        let milestone = app.buttons["wealth-import-milestone"].firstMatch
        reveal(milestone, app)
        XCTAssertTrue(app.staticTexts["Marcos de importação"].exists)
        XCTAssertTrue(milestone.exists)
    }
    @MainActor func testGroupedImportBulkRemovalsAreOptInAndPreserveOtherBroker() {
        let app=openGroupedImport()
        let remove=app.switches["import-remove-absent"];reveal(remove,app);XCTAssertEqual(remove.value as? String,"0")
        remove.switches.firstMatch.exists ? remove.switches.firstMatch.tap():remove.tap()
        XCTAssertEqual(app.staticTexts["import-selection-count"].label,"54 posições · 3 remoções")
        app.buttons["import-confirm"].tap();XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:8))
        tab("Patrimônio",app);app.buttons["Carteira de investimentos"].tap()
        let ubs=app.staticTexts["T0993"];reveal(ubs,app);XCTAssertTrue(ubs.exists)
        XCTAssertFalse(app.staticTexts["T0503"].exists)
    }
    @MainActor func testFamilyGroupedImportRequiresOwnerAndKeepsOtherPerson() {
        let app=openGroupedImport(family:true)
        XCTAssertEqual(app.staticTexts["import-selection-count"].label,"54 posições · 0 remoções")
        let remove=app.switches["import-remove-absent"];reveal(remove,app)
        remove.switches.firstMatch.exists ? remove.switches.firstMatch.tap():remove.tap()
        XCTAssertEqual(app.staticTexts["import-selection-count"].label,"54 posições · 3 remoções")
        app.buttons["import-confirm"].tap();XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:8))
        app.buttons["Família"].tap();app.buttons["Bruno"].tap()
        tab("Patrimônio",app);app.buttons["Carteira de investimentos"].tap()
        XCTAssertTrue(app.staticTexts["T1013"].waitForExistence(timeout:3));XCTAssertFalse(app.staticTexts["T0603"].exists)
    }
    @MainActor func testLargeTextKeepsIncomeEntryReachable() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--disable-market-network","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"];app.launch()
        tab("Renda",app)
        let entry=app.buttons["Registrar renda ou custo"];reveal(entry,app);entry.tap();XCTAssertTrue(app.textFields["Identificação"].waitForExistence(timeout:3))
    }
    @MainActor func testFamilyScopeChangesVisibleHoldingsAndKeepsSharedGoal() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--family-demo","--disable-market-network"];app.launch()
        XCTAssertTrue(app.buttons["Família"].waitForExistence(timeout:5))
        app.buttons["Família"].tap();app.buttons["Bruno"].tap()
        tab("Patrimônio",app);app.buttons["Carteira de investimentos"].tap()
        XCTAssertTrue(app.staticTexts["ETF EXEMPLO"].waitForExistence(timeout:3))
        XCTAssertFalse(app.staticTexts["AÇÃO EXEMPLO"].exists)
        tab("Plano",app);app.buttons["Configurar meu plano"].tap()
        app.buttons["Continuar"].tap()
        XCTAssertTrue(app.buttons["Ana"].waitForExistence(timeout:3));XCTAssertTrue(app.buttons["Bruno"].exists)
        XCTAssertFalse(app.datePickers["Nascimento"].exists)
    }
    @MainActor func testPendingAdmissionIsResumableAndDoesNotOfferCreatingAnotherFamily() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--reset-ui-data","--family-admission-demo","--disable-market-network"];app.launch()
        XCTAssertTrue(app.staticTexts["family-admission-pending"].waitForExistence(timeout:5))
        app.buttons["Perfil e ajustes"].tap()
        let family=app.buttons["Família · convites e sincronização"];reveal(family,app);family.tap()
        XCTAssertTrue(app.buttons["Concluir entrada na família"].waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["Ativar família com iCloud"].exists)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Entrada pendente recuperável";shot.lifetime = .keepAlways;add(shot)
    }
    @MainActor func testAdmissionTimeoutReturnsToRetryAndOffersDiagnostics() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--reset-ui-data", "--family-admission-demo",
                               "--family-admission-timeout-demo", "--disable-market-network"]
        app.launch()
        XCTAssertTrue(app.staticTexts["family-admission-pending"].waitForExistence(timeout: 5))
        app.buttons["Perfil e ajustes"].tap()
        let family = app.buttons["Família · convites e sincronização"]
        reveal(family, app)
        family.tap()
        let retry = app.collectionViews.buttons["Concluir entrada na família"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        retry.tap()
        let failure = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "O iCloud demorou")).firstMatch
        XCTAssertTrue(failure.waitForExistence(timeout: 6))
        XCTAssertTrue(retry.isEnabled)
        XCTAssertTrue(app.staticTexts["Detalhes para suporte"].exists)
        XCTAssertFalse(app.buttons["Ativar família com iCloud"].exists)
    }
    @MainActor private func openFamilyUpload(ongoing:Bool=false,throttled:Bool=false)->XCUIApplication {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--family-demo","--family-upload-demo","--disable-market-network"]+(ongoing ? ["--family-upload-ongoing"]:[])+(throttled ? ["--family-upload-throttled"]:[]);app.launch()
        XCTAssertTrue(app.buttons["Perfil e ajustes"].waitForExistence(timeout:5));app.buttons["Perfil e ajustes"].tap()
        let family=app.buttons["Família · convites e sincronização"];reveal(family,app);family.tap()
        XCTAssertTrue(app.navigationBars["Família"].waitForExistence(timeout:3));return app
    }
    @MainActor func testFamilyChunkLimitShowsSpecificErrorAndSafeShareableDiagnostic() {
        let app=openFamilyUpload()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","CK-27")).firstMatch.waitForExistence(timeout:3))
        XCTAssertFalse(app.staticTexts["Sincronizado"].exists)
        let details=app.buttons["Detalhes para suporte"];reveal(details,app);details.tap()
        let diagnostic=app.staticTexts["family-sync-diagnostic"];reveal(diagnostic,app)
        XCTAssertTrue(diagnostic.label.contains("stage: publish.chunks"));XCTAssertTrue(diagnostic.label.contains("batchRecordLimit: 4"))
        XCTAssertFalse(diagnostic.label.contains("R$"));XCTAssertFalse(diagnostic.label.contains("family-root"))
        XCTAssertTrue(app.buttons["family-share-diagnostic"].exists)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Sincronização · diagnóstico de blocos";shot.lifetime = .keepAlways;add(shot)
    }
    @MainActor func testFamilyChunkProgressDisablesRepeatedSend() {
        let app=openFamilyUpload(ongoing:true)
        XCTAssertTrue(app.staticTexts["family-upload-progress"].waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["Sincronizar agora"].isEnabled)
        XCTAssertFalse(app.staticTexts["Sincronizado"].exists)
    }
    @MainActor func testFamilyThrottleShowsRetryTimeWithoutAllowingEarlyResend() {
        let app=openFamilyUpload(throttled:true)
        XCTAssertFalse(app.buttons["Sincronizar agora"].isEnabled)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","Nova tentativa automática")).firstMatch.waitForExistence(timeout:3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","CK-7")).firstMatch.exists)
    }
    @MainActor func testOnboardingDoesNotClaimPendingInvitationIsAlreadyConfirmed() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--test-onboarding","--reset-ui-data","--family-admission-demo","--disable-market-network"];app.launch()
        app.buttons["Continuar"].tap()
        XCTAssertTrue(app.staticTexts["family-admission-pending"].waitForExistence(timeout:3))
        XCTAssertFalse(app.staticTexts["Você já está em uma família"].exists)
        XCTAssertTrue(app.buttons["Concluir entrada na família"].exists)
    }
    @MainActor func testEmptyIndividualScopeExplainsOwnershipAndKeepsFamilyAccessible() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--family-demo","--empty-family-guest","--disable-market-network"];app.launch()
        app.buttons["Família"].tap();app.buttons["Bruno"].tap()
        let family=app.buttons["Ver patrimônio da família"];reveal(family,app);XCTAssertTrue(family.exists)
        XCTAssertTrue(app.staticTexts["Visão individual de Bruno"].exists)
        family.tap();XCTAssertTrue(app.buttons["Família"].waitForExistence(timeout:3))
    }
    @MainActor func testFamilyActivationRequiresConsentAndKeepsSoloWithoutICloud() {
        let app=launch(demo:false,reset:true)
        app.buttons["Perfil e ajustes"].tap()
        let family=app.buttons["Família · convites e sincronização"];reveal(family,app);family.tap()
        let activate=app.buttons["Ativar família com iCloud"];reveal(activate,app)
        XCTAssertFalse(activate.isEnabled)
        fill(app.textFields["Como você quer ser chamado"],"Ana")
        let reviewed=app.switches["Conferi que os registros atuais são meus"];reviewed.switches.firstMatch.exists ? reviewed.switches.firstMatch.tap():reviewed.tap()
        let consent=app.switches["Aceito enviar os registros ao iCloud e compartilhar a gestão financeira com os adultos convidados"];reveal(consent,app);consent.switches.firstMatch.exists ? consent.switches.firstMatch.tap():consent.tap()
        reveal(activate,app);XCTAssertTrue(activate.isEnabled);activate.tap()
        let error=app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","Este espaço pertence a outra conta iCloud. Reconecte a conta correta.")).firstMatch;reveal(error,app);XCTAssertTrue(error.exists)
        XCTAssertFalse(app.buttons["Minha visão"].exists)
    }

    @MainActor func testFamilyPropertyRequiresExplicitSharesAndShowsEachPersonsValue() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--family-demo","--disable-market-network"];app.launch()
        tab("Patrimônio",app);let addProperty=app.buttons["Adicionar imóvel ou lote"];reveal(addProperty,app);addProperty.tap()
        let joint=app.switches["Dividir entre integrantes"]
        joint.switches.firstMatch.exists ? joint.switches.firstMatch.tap():joint.tap()
        fill(app.textFields["Ana (%)"],"60");fill(app.textFields["Bruno (%)"],"40")
        fill(app.textFields["Identificação"],"Casa conjunta de teste")
        fill(app.textFields["Valor estimado do imóvel inteiro"],"10000000")
        let save=app.buttons["Salvar"];reveal(save,app);save.tap()
        XCTAssertTrue(app.staticTexts["Casa conjunta de teste"].waitForExistence(timeout:3))
        app.buttons["Família"].tap();app.buttons["Bruno"].tap()
        let row=app.buttons.containing(.staticText,identifier:"Casa conjunta de teste").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:3));XCTAssertTrue(row.label.contains("40.000"))
    }

    @MainActor func testFamilyCashIsSavedForSelectedOwner() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--family-demo","--disable-market-network"];app.launch()
        app.buttons["Perfil e ajustes"].tap()
        func openGoals() {let button=app.buttons["Metas de alocação e caixa"];reveal(button,app);button.tap()}
        func chooseBruno() {
            let picker=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Titular do caixa")).firstMatch
            reveal(picker,app);picker.tap();app.buttons["Bruno"].tap()
        }
        openGoals()
        let field=app.textFields["Saldo livre confirmado (opcional)"];reveal(field,app);fill(field,"75000")
        app.buttons["Salvar"].tap()
        openGoals();reveal(field,app);XCTAssertTrue((field.value as? String ?? "").contains("750,00"))
        chooseBruno();XCTAssertFalse((field.value as? String ?? "").contains("750"));fill(field,"0")
        app.buttons["Salvar"].tap()
        openGoals();reveal(field,app);XCTAssertTrue((field.value as? String ?? "").contains("750,00"))
        chooseBruno();XCTAssertTrue((field.value as? String ?? "").contains("0,00"))
    }

    @MainActor func testSavedPlanImmediatelyUpdatesHomeAndPreservesTabHistory() {
        let app=launch();tab("Plano",app);app.buttons["Configurar meu plano"].tap()
        for _ in 0..<2 {app.buttons["Continuar"].tap()}
        let confirmation=app.switches["Entendi e confirmei estas hipóteses"];reveal(confirmation,app)
        confirmation.switches.firstMatch.exists ? confirmation.switches.firstMatch.tap():confirmation.tap()
        app.buttons["Continuar"].tap()
        let save=app.buttons["Guardar meu plano"];reveal(save,app);save.tap()
        tab("Início",app)
        XCTAssertTrue(app.staticTexts["goal-progress"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["goal-required"].exists)
        tab("Plano",app);XCTAssertTrue(app.navigationBars["Meu plano"].exists)
    }
    @MainActor func testPlanShowsMonthlyGapForecastAndFamilyAges() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--family-demo", "--plan-insight-demo", "--disable-market-network"]
        app.launch()
        tab("Plano", app)
        let extra = app.staticTexts["plan-monthly-shortfall"]
        XCTAssertTrue(extra.waitForExistence(timeout: 8))
        capturePlan("01a-plano-resumo-topo", in: app)
        reveal(extra, app)
        XCTAssertTrue(extra.label.contains("R$"))
        XCTAssertTrue(app.staticTexts["plan-current-month-gap"].exists)
        capturePlan("01-plano-resumo", in: app)

        let evolution = app.buttons["Linha do tempo"]
        for _ in 0..<5 where !evolution.isHittable { app.swipeDown() }
        evolution.tap()
        XCTAssertTrue(app.staticTexts["Patrimônio e renda no tempo"].waitForExistence(timeout: 5))
        app.buttons["plan-evolution-metric"].tap()
        app.buttons["Renda mensal"].tap()
        capturePlan("02-plano-evolucao-renda", in: app)
        let alert = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Primeiro mês sem cobertura")).firstMatch
        reveal(alert, app)
        let yearPicker = app.buttons["plan-year-picker"]
        reveal(yearPicker, app)
        let previousValue = yearPicker.value as? String
        yearPicker.tap()
        let currentYear = String(Calendar.current.component(.year, from: Date()))
        let currentYearOption = app.buttons[currentYear].firstMatch
        XCTAssertTrue(currentYearOption.waitForExistence(timeout: 4))
        currentYearOption.tap()
        XCTAssertEqual(yearPicker.value as? String, currentYear)
        XCTAssertNotEqual(previousValue, currentYear)
        let age = app.descendants(matching: .any)["plan-age-ui-owner"]
        reveal(age, app)
        XCTAssertEqual(age.label, "Ana")
        XCTAssertEqual(age.value as? String, "40 anos")
        XCTAssertEqual(app.descendants(matching: .any)["plan-age-ui-guest"].value as? String, "35 anos")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND value == %@", "Clara", "8 anos")).firstMatch.exists)
        capturePlan("03-plano-idades", in: app)
        let end = app.buttons["Fim do plano"]
        for _ in 0..<5 where !end.isHittable { app.swipeDown() }
        end.tap()
        let capital = app.staticTexts["plan-year-capital"]
        reveal(capital, app)
        XCTAssertFalse(capital.label.contains("-R$"))
        XCTAssertTrue(app.staticTexts["plan-year-income"].exists)
    }

    @MainActor func testDesiredIncomeExpandsExpenseAndDependentBreakdowns() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--family-demo", "--plan-insight-demo", "--disable-market-network"]
        app.launch()
        tab("Plano", app)
        app.buttons["Renda desejada"].tap()
        XCTAssertTrue(app.staticTexts["Total mensal do orçamento"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Meta acima do orçamento em"].exists)
        let housing = app.buttons["plan-budget-group-Casa e contas"]
        reveal(housing, app)
        let rent = app.staticTexts["Aluguel ou prestação da moradia"]
        XCTAssertFalse(rent.exists)
        housing.tap()
        XCTAssertTrue(rent.exists)
        housing.tap()
        XCTAssertFalse(rent.exists)
        let dependents = app.buttons["plan-budget-group-Dependentes"]
        reveal(dependents, app)
        dependents.tap()
        reveal(app.staticTexts["Escola, faculdade e cursos"], app)
        XCTAssertTrue(app.staticTexts["Clara"].exists)
        capturePlan("04-plano-orcamento", in: app)
    }

    @MainActor func testStrategicScenarioCanBeSavedAndReopened() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--family-demo", "--plan-insight-demo", "--disable-market-network", "--reset-ui-data"]
        app.launch()
        tab("Plano", app)
        let start = app.buttons["Simular mudanças"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        reveal(start, app)
        start.tap()
        XCTAssertTrue(app.navigationBars["Simular mudanças"].waitForExistence(timeout: 5))

        fill(app.textFields["Nome do cenário"], "Alugar apartamento")
        let addProperty = app.buttons["Alugar ou vender um imóvel"]
        reveal(addProperty, app)
        addProperty.tap()
        let asset = app.buttons["plan-event-asset"]
        XCTAssertTrue(asset.waitForExistence(timeout: 5))
        asset.tap()
        app.buttons["Apartamento Exemplo"].tap()
        let rent = app.textFields["Aluguel mensal da parcela no plano"]
        reveal(rent, app)
        fill(rent, "320000")
        app.navigationBars["Simular uso de um bem"].buttons["Usar no cenário"].tap()
        let rentalAction = app.buttons["Receber aluguel · Apartamento Exemplo"]
        reveal(rentalAction, app)

        let save = app.buttons["Salvar rascunho"]
        reveal(save, app)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let duplicate = app.buttons["Duplicar rascunho"]
        reveal(duplicate, app)
        capturePlan("05-rascunho-salvo", in: app)
        app.navigationBars["Simular mudanças"].buttons["Fechar"].tap()

        for _ in 0..<4 where !start.isHittable { app.swipeDown() }
        XCTAssertTrue(start.isHittable)
        start.tap()
        let open = app.buttons["Abrir rascunho salvo"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        app.buttons["Alugar apartamento"].tap()
        XCTAssertEqual(app.textFields["Nome do cenário"].value as? String, "Alugar apartamento")
        reveal(rentalAction, app)
    }

    @MainActor func testStrategicMonthReviewConfirmsAndReopensObservedAmounts() {
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.unlockedTestArguments + ["--ui-testing", "--demo", "--family-demo", "--plan-insight-demo", "--complete-plan-review-demo", "--disable-market-network", "--reset-ui-data"]
        app.launch()
        tab("Plano", app)
        app.buttons["Linha do tempo"].tap()
        let entry = app.buttons["Revisar o mês · real x previsto"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        reveal(entry, app)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Revisar o mês"].waitForExistence(timeout: 5))
        let fields = [
            ("Patrimônio líquido no fim do mês", "65000000"),
            ("Aportes menos retiradas no mês", "200000"),
            ("Renda passiva recebida menos custos pagos", "25000")
        ]
        for (name, value) in fields {
            let field = app.textFields[name]
            reveal(field, app)
            fill(field, value)
        }
        let confirm = app.buttons["plan-review-confirm"]
        reveal(confirm, app)
        XCTAssertFalse(confirm.isEnabled)
        let checked = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "Conferi os valores de")).firstMatch
        checked.switches.firstMatch.exists ? checked.switches.firstMatch.tap() : checked.tap()
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        let recorded = app.staticTexts["Patrimônio líquido informado"]
        reveal(recorded, app)
        let reference = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Referência congelada em")).firstMatch
        reveal(reference, app)
        capturePlan("06-fechamento-mensal", in: app)
        app.navigationBars["Revisar o mês"].buttons["Fechar"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        let reopened = app.textFields["Patrimônio líquido no fim do mês"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        XCTAssertTrue((reopened.value as? String)?.contains("650.000,00") == true)
    }

    @MainActor private func capturePlan(_ name: String, in app: XCUIApplication) {
        let screen = XCTAttachment(screenshot: app.screenshot())
        screen.name = name
        screen.lifetime = .keepAlways
        add(screen)
    }

    @MainActor func testIncomeYearMonthReceiptNavigation() {
        let app=launch();tab("Renda",app)
        let month=app.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@","novembro")).firstMatch
        reveal(month,app);month.tap()
        XCTAssertTrue(app.staticTexts["Itens recebidos ou pagos"].waitForExistence(timeout:4))
        let item=app.buttons.containing(.staticText,identifier:"Aluguel Exemplo").firstMatch
        reveal(item,app);item.tap()
        XCTAssertTrue(app.navigationBars["Detalhe do recebimento"].waitForExistence(timeout:4))
        XCTAssertTrue(app.staticTexts["Lançamento manual."].exists)
    }

    @MainActor func testContributionRequiresConfirmationAndKeepsItsOwnRecord() {
        let app=launch();tab("Plano",app)
        let entry=app.buttons["Aportes e retiradas confirmados"];reveal(entry,app);entry.tap()
        let save=app.buttons["Registrar movimento de capital"]
        fill(app.textFields["Valor confirmado"],"1000")
        fill(app.textFields["Observação"],"Aporte confirmado de teste")
        reveal(save,app);XCTAssertFalse(save.isEnabled)
        let confirmation=app.switches["Conferi a origem e confirmei o valor"];reveal(confirmation,app)
        confirmation.switches.firstMatch.exists ? confirmation.switches.firstMatch.tap():confirmation.tap()
        reveal(save,app);save.tap()
        let record=app.staticTexts["Aporte confirmado de teste"];reveal(record,app);XCTAssertTrue(record.exists)
    }

    @MainActor func testContributionReferenceSearchFindsOlderRowsAndSortsNewestFirst() {
        let app = launch(arguments: ["--contribution-reference-demo"])
        tab("Plano", app)
        let entry = app.buttons["Aportes e retiradas confirmados"]
        reveal(entry, app)
        entry.tap()
        let open = app.buttons["contribution-open-reference"]
        reveal(open, app)
        open.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("conciliacao reserva 1250,00")

        let matchingIDs = ["contribution-reference-new", "contribution-reference-old", "contribution-reference-archive"]
        let results = app.buttons.matching(NSPredicate(format: "identifier IN %@", matchingIDs))
        XCTAssertTrue(results.element(boundBy: 2).waitForExistence(timeout: 5))
        XCTAssertEqual(results.allElementsBoundByIndex.map(\.identifier), matchingIDs)
        XCTAssertFalse(app.buttons["contribution-reference-excluded"].exists)

        let filters = app.descendants(matching: .any)["contribution-reference-filters"].firstMatch
        filters.tap()
        let periods = app.buttons["contribution-filter-period"]
        reveal(periods, app)
        periods.tap()
        app.buttons["Últimos 30 dias"].tap()
        XCTAssertFalse(app.buttons["contribution-reference-archive"].exists)
        let recent = app.buttons["contribution-reference-new"]
        reveal(recent, app)
        recent.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertTrue(open.label.contains("Alterar referência"))

        open.tap()
        app.buttons["Sem referência"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertTrue(open.label.contains("Buscar no extrato"))
    }

    @MainActor func testHomeSeparatesIncomeAssetsAndKeepsWholeWealthVisible() {
        let app=launch();XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["home-recurring-income"].exists)
        let others=app.buttons.containing(.staticText,identifier:"Demais bens").firstMatch;reveal(others,app);others.tap()
        XCTAssertTrue(app.navigationBars["Bens e renda"].waitForExistence(timeout:3))
        XCTAssertTrue(app.segmentedControls.buttons["Demais bens"].isSelected)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="patrimonio-demais-bens";shot.lifetime = .keepAlways;add(shot)
    }
    @MainActor private func openIncomeTypes(family:Bool=false,hidden:Bool=false)->XCUIApplication {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--income-types-demo","--disable-market-network"]+(family ? ["--family-demo"]:[]);app.launch()
        XCTAssertTrue(app.staticTexts["home-net-worth"].waitForExistence(timeout:5))
        if hidden {app.buttons["Ocultar ou mostrar valores"].tap()}
        let income=app.buttons.containing(.staticText,identifier:"Geram renda").firstMatch;reveal(income,app);income.tap()
        XCTAssertTrue(app.navigationBars["Bens e renda"].waitForExistence(timeout:3));return app
    }
    @MainActor func testIncomeTypesChartsSwitchMetricAndFilterGroupedItems() {
        let app=openIncomeTypes()
        let metric=app.segmentedControls["income-chart-metric"];reveal(metric,app)
        let pie=app.descendants(matching:.any).matching(identifier:"income-wealth-chart").firstMatch;XCTAssertTrue(pie.exists)
        let wealthShot=XCTAttachment(screenshot:app.screenshot());wealthShot.name="Patrimônio por tipo · gráfico";wealthShot.lifetime = .keepAlways;add(wealthShot)
        metric.buttons["Renda mensal"].tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"income-monthly-chart").firstMatch.waitForExistence(timeout:3))
        let incomeShot=XCTAttachment(screenshot:app.screenshot());incomeShot.name="Renda mensal por tipo · gráfico";incomeShot.lifetime = .keepAlways;add(incomeShot)
        let fii=app.buttons["income-type-fiis"];reveal(fii,app);fii.tap()
        let group=app.buttons["income-group-fiis"];reveal(group,app);XCTAssertTrue(group.exists)
        XCTAssertFalse(app.buttons["income-group-stocks"].exists)
        let item=app.staticTexts["FII EXEMPLO · Corretora Exemplo"];reveal(item,app);XCTAssertTrue(item.exists)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Renda por tipo · FIIs e detalhes";shot.lifetime = .keepAlways;add(shot)
    }
    @MainActor func testIncomeTypesFamilyScopeRespectsJointPropertyShare() {
        let app=openIncomeTypes(family:true)
        let metric=app.segmentedControls["income-chart-metric"];reveal(metric,app)
        let property=app.buttons["income-type-properties"];reveal(property,app);property.tap()
        let group=app.buttons["income-group-properties"];reveal(group,app);XCTAssertTrue(group.exists)
        app.buttons["Família"].tap();app.buttons["Bruno"].tap()
        let total=app.staticTexts["income-assets-total"]
        let updated=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","250.000,00"),object:total)
        XCTAssertEqual(XCTWaiter.wait(for:[updated],timeout:5),.completed)
        XCTAssertTrue(app.buttons["income-group-properties"].exists)
        XCTAssertFalse(app.buttons["income-group-stocks"].exists)
    }
    @MainActor func testIncomeTypesChartsRespectHiddenValues() {
        let app=openIncomeTypes(hidden:true)
        let message=app.staticTexts["Gráficos ocultos enquanto seus valores estão protegidos"];reveal(message,app);XCTAssertTrue(message.exists)
        XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"income-wealth-chart").firstMatch.exists)
    }
    @MainActor func testIncomeBudgetAppliesOneTotalAndAssumptionsExplainTheRates() {
        let app=launch();tab("Plano",app);app.buttons["Configurar meu plano"].tap();app.buttons["Calcular renda desejada"].tap()
        fill(app.textFields["Aluguel ou prestação da moradia"],"200000")
        app.buttons["income-budget-next"].tap();app.buttons["income-budget-next"].tap()
        fill(app.textFields["Plano de saúde dos adultos"],"50000")
        app.buttons["income-budget-next"].tap()
        let addDependent=app.buttons["Adicionar dependente"];reveal(addDependent,app);addDependent.tap()
        let school=app.textFields["Escola, faculdade e cursos"];reveal(school,app);fill(school,"150000")
        app.buttons["income-budget-next"].tap()
        fill(app.textFields["Viagens e férias"],"1200000")
        app.buttons["income-budget-next"].tap()
        XCTAssertTrue(app.staticTexts["income-budget-total"].label.contains("5.000"))
        let use=app.buttons["Usar esta renda desejada"];reveal(use,app);use.tap()
        XCTAssertTrue((app.textFields["Renda mensal em reais de hoje"].value as? String ?? "").contains("5.000"))
        app.buttons["Continuar"].tap();app.buttons["Continuar"].tap()
        XCTAssertTrue(app.staticTexts["Como o patrimônio pode sustentar a renda?"].exists)
        XCTAssertFalse(app.textFields["Inflação ilustrativa (% a.a.)"].exists)
        let confirmation=app.switches["Entendi e confirmei estas hipóteses"];reveal(confirmation,app);XCTAssertEqual(confirmation.value as? String,"0")
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="hipoteses-explicadas";shot.lifetime = .keepAlways;add(shot)
    }
    @MainActor func testNewJointInvestmentShowsEachShareWithoutDuplicateFamilyAsset() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--demo","--family-demo","--disable-market-network"];app.launch()
        tab("Patrimônio",app);app.buttons["Carteira de investimentos"].tap();app.buttons["Novo investimento"].tap()
        let joint=app.switches["Bem adquirido em conjunto"];joint.switches.firstMatch.exists ? joint.switches.firstMatch.tap():joint.tap()
        fill(app.textFields["Ana (%)"],"60");fill(app.textFields["Bruno (%)"],"40")
        fill(app.textFields["Código ou nome do investimento"],"JOINT3")
        let quantity=app.textFields["Quantidade (se informada)"];reveal(quantity,app);fill(quantity,"10")
        let value=app.textFields["Valor total atualizado (opcional)"];reveal(value,app);fill(value,"100000")
        app.buttons["Salvar"].tap()
        let row=app.buttons.containing(.staticText,identifier:"JOINT3").firstMatch;reveal(row,app);XCTAssertTrue(row.label.contains("1.000"))
        app.buttons["Família"].tap();app.buttons["Bruno"].tap()
        XCTAssertTrue(row.label.contains("400,00"));XCTAssertTrue(row.label.contains("adquirido em conjunto"))
    }
    @MainActor func testWizardMoneyMaskAndDependentStep() {
        let app=launch();tab("Plano",app);app.buttons["Configurar meu plano"].tap()
        XCTAssertTrue(app.staticTexts["Etapa 1 de 4 · Renda desejada"].waitForExistence(timeout:4))
        let first=XCTAttachment(screenshot:app.screenshot());first.name="wizard-renda";first.lifetime = .keepAlways;add(first)
        let field=app.textFields["Renda mensal em reais de hoje"]
        field.tap();field.typeText("00")
        XCTAssertTrue((field.value as? String ?? "").contains("500.000,00"),field.value as? String ?? "missing")
        // The existing amount remains formatted while editing.
        XCTAssertTrue((field.value as? String ?? "").contains("R$"))
        app.buttons["Calcular renda desejada"].tap()
        for _ in 0..<3 {app.buttons["income-budget-next"].tap()}
        XCTAssertTrue(app.staticTexts["Etapa 4 de 6 · Dependentes"].waitForExistence(timeout:3))
        let addChild=app.buttons["Adicionar dependente"];reveal(addChild,app);addChild.tap()
        let child=app.textFields["Nome ou apelido"];reveal(child,app);XCTAssertTrue(child.exists)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="wizard-dependentes";shot.lifetime = .keepAlways;add(shot)
    }

}

final class OnboardingUITests:XCTestCase {
    override func setUpWithError() throws {continueAfterFailure=false}
    @MainActor private func launch(reset:Bool=true)->XCUIApplication {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--test-onboarding","--disable-market-network"]+(reset ? ["--reset-ui-data"]:[]);app.launch();return app
    }
    @MainActor func testFirstLaunchExplainsFamilyAndCompletesOnlyOnce() {
        let app=launch()
        XCTAssertTrue(app.navigationBars["Bem-vindo ao iNVEST"].waitForExistence(timeout:6))
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="onboarding-boas-vindas";shot.lifetime = .keepAlways;add(shot)
        app.buttons["Continuar"].tap()
        XCTAssertTrue(app.switches["Tenho um link de convite"].exists)
        for _ in 0..<3 {app.buttons["Continuar"].tap()}
        let enter=app.buttons["Entrar no iNVEST"]
        for _ in 0..<6 {if enter.isHittable {break};app.swipeUp()}
        enter.tap()
        XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:6))
        app.terminate();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--test-onboarding","--disable-market-network"];app.launch()
        XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:6))
    }
    @MainActor func testDraftResumesAndRejectsForeignInvitationLink() {
        let app=launch();app.buttons["Continuar"].tap()
        let toggle=app.switches["Tenho um link de convite"]
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap():toggle.tap()
        let field=app.textFields["Cole o link de convite iCloud"];field.tap();field.typeText("https://example.com/share/test")
        app.buttons["Conferir convite"].tap()
        XCTAssertTrue(app.staticTexts["Use o link original de convite, começando com https://www.icloud.com/share/."].waitForExistence(timeout:3))
        app.terminate();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--test-onboarding","--disable-market-network"];app.launch()
        XCTAssertTrue(app.staticTexts["Etapa 2 de 5 · Sua família"].waitForExistence(timeout:6))
        XCTAssertEqual(app.switches["Tenho um link de convite"].value as? String,"1")
    }
    @MainActor func testInitialAnswersReachPlanWithoutConfirmingAssumptions() {
        let app=launch();app.buttons["Continuar"].tap();app.buttons["Continuar"].tap()
        func enable(_ name:String) {let t=app.switches[name];for _ in 0..<5 {if t.isHittable {break};app.swipeUp()};t.switches.firstMatch.exists ? t.switches.firstMatch.tap():t.tap()}
        enable("Quero começar meu plano agora")
        XCTAssertEqual(app.switches["Quero começar meu plano agora"].value as? String,"1",app.debugDescription)
        let stateShot=XCTAttachment(screenshot:app.screenshot());stateShot.name="onboarding-perfil";stateShot.lifetime = .keepAlways;add(stateShot)
        enable("Conferi minha data de nascimento")
        app.buttons["Continuar"].tap()
        let income=app.textFields["Renda mensal desejada"];income.tap();income.typeText("500000")
        let contribution=app.textFields["Aporte mensal livre após despesas"];contribution.tap();contribution.typeText("100000")
        app.buttons["Continuar"].tap()
        let enter=app.buttons["Entrar no iNVEST"];for _ in 0..<6 {if enter.isHittable {break};app.swipeUp()};enter.tap()
        XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:6))
        app.tabBars.buttons["Plano"].tap();app.buttons["Configurar meu plano"].tap()
        XCTAssertTrue((app.textFields["Renda mensal em reais de hoje"].value as? String ?? "").contains("5.000,00"))
        for _ in 0..<2 {app.buttons["Continuar"].tap()}
        let check=app.switches["Entendi e confirmei estas hipóteses"];for _ in 0..<6 {if check.isHittable {break};app.swipeUp()}
        XCTAssertEqual(check.value as? String,"0")
    }
    @MainActor func testExistingPortfolioKeepsDirectAccess() {
        let app=XCUIApplication();app.launchArguments=XCUIApplication.unlockedTestArguments + ["--ui-testing","--test-onboarding","--demo","--reset-ui-data","--disable-market-network"];app.launch()
        XCTAssertTrue(app.navigationBars["Início"].waitForExistence(timeout:6))
        XCTAssertFalse(app.navigationBars["Bem-vindo ao iNVEST"].exists)
    }

}
