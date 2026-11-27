import SwiftUI
import InvestCore

/// Brazilian currency input: digits are entered as cents; blank optional values stay unknown.
struct MoneyField:View {
    let title:String
    private var value:Binding<String>
    private let showTitle:Bool
    init(_ title:String,value:Binding<Decimal>,showTitle:Bool=true) {
        self.showTitle=showTitle
        self.title=title
        self.value=Binding(get:{FinancialFormat.editable(value.wrappedValue)},set:{value.wrappedValue=FinancialFormat.parse($0) ?? 0})
    }
    init(_ title:String,text:Binding<String>,showTitle:Bool=true) {self.title=title;value=text;self.showTitle=showTitle}
    private var masked:Binding<String> {Binding(get:{guard let number=FinancialFormat.parse(value.wrappedValue) else{return ""};return FinancialFormat.money(number)},set:{text in
        let digits=String(text.filter{$0.isASCII && $0.isNumber}.suffix(14))
        guard !digits.isEmpty else{value.wrappedValue="";return}
        let number=(Decimal(string:digits) ?? 0)/100
        value.wrappedValue=FinancialFormat.editable(text.contains("-") ? -number:number)
    })}
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if showTitle {Text(title).font(.caption).foregroundStyle(.secondary)}
            CurrencyInput(title:title,value:masked).frame(minHeight:44)
        }
    }
}

private struct CurrencyInput:UIViewRepresentable {
    let title:String
    let value:Binding<String>
    final class Coordinator:NSObject {
        var value:Binding<String>
        init(_ value:Binding<String>) {self.value=value}
        @objc func changed(_ field:UITextField) {
            value.wrappedValue=field.text ?? ""
            field.text=value.wrappedValue
            field.selectedTextRange=field.textRange(from:field.endOfDocument,to:field.endOfDocument)
        }
    }
    func makeCoordinator()->Coordinator {Coordinator(value)}
    func makeUIView(context:Context)->UITextField {
        let field=UITextField()
        field.keyboardType = .numberPad
        field.font = .preferredFont(forTextStyle:.body)
        field.adjustsFontForContentSizeCategory=true
        field.accessibilityLabel=title;field.placeholder=title
        field.addTarget(context.coordinator,action:#selector(Coordinator.changed(_:)),for:.editingChanged)
        return field
    }
    func updateUIView(_ field:UITextField,context:Context) {
        context.coordinator.value=value
        if field.text != value.wrappedValue {field.text=value.wrappedValue}
    }
}
