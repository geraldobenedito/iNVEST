import Foundation

public enum FamilyInviteLink {
    public static func parse(_ text:String)->URL? {
        guard let c=URLComponents(string:text.trimmingCharacters(in:.whitespacesAndNewlines)),
              c.scheme?.lowercased()=="https",let host=c.host?.lowercased(),
              ["icloud.com","www.icloud.com"].contains(host),c.user==nil,c.password==nil,
              c.port==nil || c.port==443,c.path.hasPrefix("/share/"),c.path.count>7 else{return nil}
        return c.url
    }
}
