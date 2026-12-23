/// Returns prepared records. By default every domain is set up as Migadu asks for.
struct DemoDNSResolver: DNSResolver {
    var mailServers = ["aspmx1.migadu.com", "aspmx2.migadu.com"]
    var texts = ["v=spf1 include:spf.migadu.com -all"]
    var hasDKIM = true
    var failure: DNSError?

    func records(of name: String, _ type: DNSRecordType) async throws -> [String] {
        if let failure { throw failure }
        switch type {
        case .mx: return mailServers
        case .txt: return texts
        case .cname: return hasDKIM ? [name.replacing("._domainkey.", with: ".") + "._domainkey.migadu.com"] : []
        }
    }
}
