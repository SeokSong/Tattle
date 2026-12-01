// turns head-office street addresses into coordinates with Apple's geocoder (developer only; the app never does this)
// usage: swift scripts/geocode-addresses.swift <addresses.tsv> <out.tsv>
//   addresses.tsv: parent, city, address, source (tab separated, with a header)
//   out.tsv:       parent, city, latitude, longitude, address as Apple understood it, source
// one request a second (Apple's geocoder limits how fast it may be asked); a failure is written as an empty position
import CoreLocation
import Foundation

let args = CommandLine.arguments
guard args.count == 3, let text = try? String(contentsOfFile: args[1], encoding: .utf8) else {
    print("usage: swift scripts/geocode-addresses.swift <addresses.tsv> <out.tsv>")
    exit(2)
}
let rows = text.split(separator: "\n").dropFirst().map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
var out = ["parent\tcity\tlatitude\tlongitude\tfound\tsource"]
let geocoder = CLGeocoder()
for row in rows where row.count >= 4 {
    var done = false
    var line = "\(row[0])\t\(row[1])\t\t\tnot found\t\(row[3])"
    geocoder.geocodeAddressString(row[2]) { marks, error in
        if let mark = marks?.first, let loc = mark.location {
            let found = [mark.name, mark.locality, mark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            line = String(format: "%@\t%@\t%.5f\t%.5f\t%@\t%@", row[0], row[1], loc.coordinate.latitude, loc.coordinate.longitude, found, row[3])
        } else if let error {
            line = "\(row[0])\t\(row[1])\t\t\tnot found (\((error as NSError).code))\t\(row[3])"
        }
        done = true
    }
    // the answer comes on the main thread: keep its run loop turning while waiting (a semaphore here deadlocks)
    while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    out.append(line)
    print(line.split(separator: "\t").prefix(5).joined(separator: " | "))
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
}
try! (out.joined(separator: "\n") + "\n").write(toFile: args[2], atomically: true, encoding: .utf8)
print("wrote \(args[2])")
