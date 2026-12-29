import BreviariumKit
import Foundation
import OfficeBridge

// What `CBreviariumJNI` calls. A text goes out as a malloc'd UTF-8 C string that the C
// side frees; `nil` means there is no such office. The engine isn't thread-safe: the
// Kotlin side (`Engine.kt`) calls it from one thread.

private nonisolated(unsafe) var engine: OfficeEngine?

/// Loads the data file; the error's description on failure, `nil` on success. The bytes are
/// only read during the call, so they aren't copied.
@_cdecl("breviarium_load")
public func breviariumLoad(_ bytes: UnsafePointer<UInt8>, _ count: Int) -> UnsafeMutablePointer<CChar>? {
    do {
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes), count: count, deallocator: .none)
        engine = try OfficeEngine(data: data)
        return nil
    } catch {
        return strdup("\(error)")
    }
}

/// The transcript of an hour of the 1962 Roman office, `hour` counting from Matins.
@_cdecl("breviarium_hour")
public func breviariumHour(_ year: Int32, _ month: Int32, _ day: Int32, _ hour: Int32) -> UnsafeMutablePointer<CChar>? {
    guard let engine, CanonicalHour.allCases.indices.contains(Int(hour)) else { return nil }
    let request = OfficeRequest(hour: CanonicalHour.allCases[Int(hour)], year: Int(year), month: Int(month), day: Int(day))
    return engine.office(request).flatMap { strdup(Transcript.text($0)) }
}

@_cdecl("breviarium_sweep_count")
public func breviariumSweepCount() -> Int32 { Int32(Sweep.requests.count) }

/// One line of the comparison (`Sweep.line`).
@_cdecl("breviarium_sweep_line")
public func breviariumSweepLine(_ index: Int32) -> UnsafeMutablePointer<CChar>? {
    guard let engine, Sweep.requests.indices.contains(Int(index)) else { return nil }
    return strdup(Sweep.line(Sweep.requests[Int(index)], engine: engine))
}
