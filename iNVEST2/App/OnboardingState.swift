import Foundation
import InvestCore

struct OnboardingState:Codable,Equatable {
    var completed=false
    var step=0
    var name=""
    var hasFamilyLink=false
    var wantsPlan=false
    var birthDate=Calendar.current.date(from:DateComponents(year:1990,month:1,day:1))!
    var birthConfirmed=false
    var targetAge=60
    var monthlyGoal:Decimal=0
    var monthlyContribution:Decimal=0
}
