import Foundation
import BreviariumKit

/// Reads the real `Kalendaria/*.txt` files from a pinned DO checkout and flattens them
/// via `KalendariaResolver`.
public enum CalendarChainReader {

    /// The `Rubrics 1960 - 1960` version's `Kalendaria` inheritance chain, from the
    /// ultimate base to the most specific version — `web/www/Tabulae/data.txt`'s `base`
    /// column, walked by hand once here rather than re-parsed at build time, since this
    /// project only ever targets the one rubrics version (`do-format.md`).
    public static let chainOldestFirst = Editio.e1962.calendarChainOldestFirst

    /// `tabulaeRoot` is `.../web/www/Tabulae`.
    public static func flattenedCalendar(tabulaeRoot: URL, rite: Rite = .romanus, editio: Editio = .e1962) throws -> [String: String] {
        // The Dominican calendar "only notes the differences to Rubrics 1960" (its own
        // first line): the 1960 chain with `OP1962` on top (`data.txt`, base `Rubrics 1960`).
        // 2.0 Beta 1: the 1954 office's own chain, `1570…1954` (`docs/rubrics-da1954.md` §2).
        let chain = rite == .dominicanus ? chainOldestFirst + ["OP1962"] : editio.calendarChainOldestFirst
        let texts = try chain.map { version -> String in
            let fileURL = tabulaeRoot.appendingPathComponent("Kalendaria/\(version).txt")
            return try String(contentsOf: fileURL, encoding: .utf8)
        }
        return KalendariaResolver.flatten(textsOldestFirst: texts)
    }
}
