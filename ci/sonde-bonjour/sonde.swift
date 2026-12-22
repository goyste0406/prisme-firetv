// Sonde : reproduit l'annonce (BackupLink) et la recherche (TVSender) entre deux programmes.
import Foundation
import Network
setvbuf(stdout, nil, _IONBF, 0)
let a = CommandLine.arguments
let role = a[1], nom = a[2]
let q = DispatchQueue(label: "q")
var garde: [Any] = []
if role == "annonce" {
    let p = NWParameters.tcp; p.allowLocalEndpointReuse = true
    let l = try! NWListener(using: p, on: 0)
    let txt = nom.contains("cle") ? NWTXTRecord(["pk": Data(repeating: 7, count: 32).base64EncodedString()]) : NWTXTRecord()
    l.service = nom.contains("cle") ? .init(name: nom, type: "_prisme._tcp", txtRecord: txt) : .init(name: nom, type: "_prisme._tcp")
    l.newConnectionHandler = { c in print(nom, "CONNEXION RECUE"); c.start(queue: q) }
    l.serviceRegistrationUpdateHandler = { print(nom, "annonce", $0) }
    l.stateUpdateHandler = { print(nom, "etat", $0) }
    l.start(queue: q); garde.append(l)
    Thread.sleep(forTimeInterval: 60)
} else {
    var essaye = false
    for (n, d) in [("avecTXT", NWBrowser.Descriptor.bonjourWithTXTRecord(type: "_prisme._tcp", domain: nil)), ("sansTXT", .bonjour(type: "_prisme._tcp", domain: nil))] {
        for pp in [false, true] {
            let p = NWParameters.tcp; p.includePeerToPeer = pp
            let b = NWBrowser(for: d, using: p), t = "\(nom) \(n) p2p=\(pp)"
            b.stateUpdateHandler = { print(t, "etat", $0) }
            b.browseResultsChangedHandler = { r, _ in
                print(t, "TROUVE", r.map { "\($0.endpoint) \($0.metadata) \($0.interfaces.map(\.name))" })
                if let f = r.first, !essaye { essaye = true
                    let c = NWConnection(to: f.endpoint, using: .tcp); garde.append(c)
                    c.stateUpdateHandler = { print(t, "connexion", $0) }; c.start(queue: q) }
            }
            b.start(queue: q); garde.append(b)
        }
    }
    Thread.sleep(forTimeInterval: 20)
}
print(role, nom, "fin")
