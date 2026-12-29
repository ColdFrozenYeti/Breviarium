import Foundation
import OfficeBridge

// `OfficeSweep <breviarium-data.json>`: one line per office of the sweep, its fingerprint
// last, to standard output. `OfficeSweep <breviarium-data.json> <index>`: that office's
// whole text, to look into a difference.
guard (2...3).contains(CommandLine.arguments.count) else {
    print("Usage: OfficeSweep <breviarium-data.json> [index]")
    exit(1)
}
let engine = try OfficeEngine(data: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
if CommandLine.arguments.count == 3 {
    guard let index = Int(CommandLine.arguments[2]), Sweep.requests.indices.contains(index) else {
        print("The index goes from 0 to \(Sweep.requests.count - 1)")
        exit(1)
    }
    let request = Sweep.requests[index]
    print(request.key)
    print(engine.office(request).map(Transcript.text) ?? "none")
} else {
    for request in Sweep.requests { print(Sweep.line(request, engine: engine)) }
}
