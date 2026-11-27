import Foundation

public enum IncomeBudgetEngine {
    public static let categories:[(title:String,items:[String])]=[
        ("Casa e contas",["Aluguel ou prestação da moradia","Condomínio","IPTU e manutenção da casa","Água, energia, internet e telefone"]),
        ("Dia a dia e deslocamento",["Alimentação e mercado","Carro ou financiamento","Combustível, transporte e aplicativos","Seguro, IPVA e manutenção do carro"]),
        ("Saúde e proteção",["Plano de saúde dos adultos","Medicamentos e tratamentos","Seguros e proteção familiar"]),
        ("Viagens e qualidade de vida",["Viagens e férias","Lazer, restaurantes e atividades","Reserva para imprevistos","Outras despesas do padrão de vida"])]
    public static let childItems=["Escola, faculdade e cursos","Saúde do dependente","Cuidados e deslocamento","Outros custos do dependente"]
    public static func dependentMonthly(_ child:Dependent,at date:Date=Date())->Decimal {
        if let budget=child.budget {return budget.map(\.monthlyCost).reduce(0,+)}
        let age=MarketClient.brazilCalendar.dateComponents([.year],from:child.birthDate,to:date).year ?? 0
        if age>=child.supportUntilAge {return 0}
        return child.phases.first{age >= $0.startAge && age<$0.endAge}?.monthlyCost ?? child.monthlyCost
    }
    public static func total(budget:[BudgetItem],dependents:[Dependent],at date:Date=Date())->Decimal {budget.map(\.monthlyCost).reduce(0,+)+dependents.map{dependentMonthly($0,at:date)}.reduce(0,+)}
    public static func preparedBudget(_ original:[BudgetItem])->[BudgetItem] {
        var items=original
        for name in categories.flatMap(\.items) where !items.contains(where:{$0.name==name}) {var item=BudgetItem();item.name=name;if ["IPTU e manutenção da casa","Seguro, IPVA e manutenção do carro","Viagens e férias"].contains(name) {item.annualAmount=0};items.append(item)}
        return items
    }
    public static func preparedChild(_ original:Dependent)->Dependent {
        var child=original
        if child.budget==nil {
            child.budget=childItems.map {name in var item=BudgetItem();item.name=name;if name==childItems.last {item.monthlyCost=dependentMonthly(original)};return item}
        }
        return child
    }
}
