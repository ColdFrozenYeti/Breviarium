import Foundation

/// The line under the title before 1955 (2.0 Beta 1): DO's `$officename[2]` as
/// `occurrence()` builds it for *Divino Afflatu - 1954* (`horascommon.pl:280-830`), its
/// concurrence note at Vespers (`:1007-1330`) and the clean-up in `precedence()`
/// (`:1680-1736`). The 1960 port (`DayHeadLine.swift`) is untouched; this one runs only
/// under `Editio 1954`. Checked against the head of every 1954 page by
/// `edition1954TitleAudit` (`docs/rubrics-da1954.md` §5.3).
struct OfficeName1954 {
    /// `$officename[2]`, empty when there is none.
    var line: String
    /// `$sanctoraloffice`.
    var sanctoral: Bool
    /// The winner's path (`$winner`).
    var winner: String
    /// `$scriptura`: the temporal office whose Scripture is read under another office.
    var scriptura: String?
    /// `$comrank`: the rank of the first office commemorated.
    var comrank: Double
}

extension LiturgicalCalendarEngine {
    /// `occurrence()`'s `$officename[2]` under 1954, for the date or (`tomorrow`) the day
    /// after it, as the hour sees it.
    func officeName1954(day: Int, month: Int, year: Int, tomorrow: Bool, hour: CanonicalHour) -> OfficeName1954? {
        let resolver = SectionResolver(corpus: corpus, context: context)
        let d = tomorrow ? Computus.addDays(1, day: day, month: month, year: year) : (day: day, month: month, year: year)
        func has(_ text: String, _ pattern: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        func rank(_ path: String) -> OfficeRank? { OfficeRank(rankFieldValue: resolver.resolveRank(path: path)) }
        func rule(_ path: String) -> String {
            resolver.sectionExists(path: path, section: "Rule") ? resolver.resolve(path: path, section: "Rule") : ""
        }
        // `$tsrank`: a Scripture file's name, from its `[Rank]` or else its `[Scriptura]`.
        func scripturaTitle(_ path: String) -> String? {
            if let r = rank(path) { return r.title }
            guard resolver.sectionExists(path: path, section: "Scriptura") else { return nil }
            let text = resolver.resolve(path: path, section: "Scriptura")
            let first = text.components(separatedBy: ";;").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return first.isEmpty ? nil : first
        }
        func rankLine(_ r: OfficeRank) -> String { "\(r.title);;\(r.degreeLabel);;\(r.numericPrecedence);;\(r.communeReference)" }
        let evening = hour == .vesperae || hour == .completorium
        let dayOfWeek = Computus.dayOfWeek(day: d.day, month: d.month, year: d.year)
        let weekName = TemporalCycle.weekName(day: day, month: month, year: year, tomorrow: tomorrow)
        let rite = context.rite

        // The temporal office, titled as `officestring` titles it (with its monthday).
        var tname = Occurrence.temporalPath(day: d.day, month: d.month, year: d.year, calendar: sanctoralCalendar, corpus: corpus, context: context)
        var trank = rank(tname)
        func temporalTitle(_ path: String, _ r: OfficeRank) -> String {
            r.title + HourAssembler.monthdayTitleSuffix(office: path, day: day, month: month, year: year, tomorrow: tomorrow, modernStyle: false)
        }

        // The saint and the offices after it (`@commemoentries`); a feast moved away this
        // year is named instead (`:228-230`).
        let candidateKeys = sanctoralCalendar.candidates(day: d.day, month: d.month, year: d.year)
        var entries = candidateKeys.map { rite.adjusted("Sancti/\($0)", latin: corpus) }
        var transfered: String?
        if let first = entries.first, let firstKey = candidateKeys.first,
            !sanctoralCalendar.hasOwnTransferEntry(day: d.day, month: d.month, year: d.year),
            sanctoralCalendar.isTransferredAwayThisYear(candidateKey: firstKey, year: d.year)
        {
            transfered = first
            entries.removeFirst()
        }
        // `:166-172`: the Holy Family moved away from its Sunday (13 January 2030). A day
        // the year's table gives a temporal office to keeps it (`:163-167` comes first:
        // `g.txt`'s `01-07=Tempora/Epi1-0g`, 7 January 2029).
        if sanctoralCalendar.transferredTemporalPath(day: d.day, month: d.month, year: d.year) == nil,
            sanctoralCalendar.isTemporalTransferredAwayThisYear(path: tname, year: d.year)
        {
            transfered = tname
            tname = ""
            trank = nil
        }
        var sname: String?
        var srank: OfficeRank?
        while !entries.isEmpty {
            let path = entries.removeFirst()
            if let found = rank(path) {
                sname = path
                srank = found
                break
            }
        }
        func dropSaint() {
            sname = nil
            srank = nil
        }
        var t = trank?.numericPrecedence ?? 0
        var s = srank?.numericPrecedence ?? 0

        // `:294-358`: the saint at first and second Vespers.
        if let sname, let srank {
            if tomorrow {
                if day == 23, month == 12 {
                    dropSaint()
                } else if has(tname, #"Quadp3\-3|Quad6\-[1-3]"#) {
                    s = 1.1    // a privileged feria: the saint is commemorated only
                }
            } else if evening {
                if has(rule(sname), "No secunda Vespera") || has(rankLine(srank), "vigilia")
                    || (hour == .completorium && d.month == 11 && d.day == 1 && dayOfWeek != 6)
                    || (s < 2 && trank != nil && !(d.month == 1 && d.day > 6 && d.day < 13))
                    || (d.month == 11 && has(srank.title, "Omnium Fidelium defunctorum"))
                {
                    dropSaint()
                }
            }
        }
        if srank == nil { s = 0 }
        // `:364-386`: what the day's rank leaves of the saint.
        if srank != nil, let trank,
            (t >= 7 && s < 6) || (!has(rankLine(trank), "Dominica(?!.*Trinitatis)|Feria|Sabbato|In Octava") && t >= 6 && s < 2.1)
        {
            dropSaint()
            s = 0
            entries = []
        }
        // `:420-442`: Our Lady on Saturday.
        var scriptura: String?
        var comrank: Double = 0
        var tTitle = trank.map { temporalTitle(tname, $0) } ?? ""
        if dayOfWeek == 6, t < 1.4, s < 1.4 {
            if !tomorrow { scriptura = tname }
            if t == 1.15 {
                entries.insert(tname, at: 0)
                comrank = t
            }
            let c10 = Occurrence(corpus: corpus, context: context, calendar: sanctoralCalendar)
                .resolve(day: d.day, month: d.month, year: d.year)
                .map(\.winningPath).flatMap { $0.contains("C10") ? $0 : nil } ?? "Commune/C10"
            tname = c10
            trank = OfficeRank(title: "Sanctæ Mariæ Sabbato", degreeLabel: "Simplex", numericPrecedence: 1.3, communeReference: "vide C10")
            t = 1.3
            tTitle = "Sanctæ Mariæ Sabbato"
        }
        // `:444-474`: a lesser Sunday outranks a greater double; a double of the I class
        // yields to the greater Sundays and ferias; the Epiphany's octave day.
        if has(tTitle, "Dominica"), t < 5.1 {
            t = 4.9
        } else if has(weekName, "Adv|Quad"), s > 6, !has(sname ?? "", "12-24"), !has(rule(sname ?? ""), "Patronus") {
            s = 6.01
        }
        if has(tname, #"Epi1\-0"#), s == 5.6 { s = 2.9 }

        // `:477-512`: whose office it is.
        var sanctoral = false
        if s == 0 || has(tTitle, "Sanctæ Mariæ Sabbato") {
            sanctoral = false
        } else if s > t {
            sanctoral = true
        } else if has(tTitle, "Dominica"), !weekName.hasPrefix("Nat1") {
            if has(rule(sname ?? ""), "Festum Domini"), s >= 2, t <= 5 {
                sanctoral = true
                s = 4.9 + s / 100
            }
        }

        var line = ""
        if sanctoral, let sname, let srank {
            // `:514-660`.
            if s < 7, !has(sname, "01-01"), let trank, t >= (s >= 5 ? 2.1 : 1.5),
                !(has(srank.title, "Sangu") && has(tTitle, "Cor[dp]"))
            {
                _ = trank
                comrank = t
                line = "Commemoratio: \(tTitle)"
                if has(tname, #"Pasc5\-[13]"#) {
                    line = line.replacingFirst1954(":", with: " ad Laudes & Matutinum:")
                } else if has(tTitle, "Quattuor.*Sept") {
                    line = line.replacingFirst1954(":", with: " ad Laudes tantum:")
                }
            } else if let next = entries.first, let cr = rank(next) {
                // Before 1955 a Simplex has no second Vespers.
                if !(evening && !tomorrow && cr.numericPrecedence < 2) {
                    let c = cr.numericPrecedence
                    comrank = c
                    line = "Commemoratio: \(cr.title)"
                    let octave = has(srank.title, "infra octavam|post Octavam Asc|Vigilia Pent")
                    if s >= 6 {
                        if c < 4.2, c != 2.1, !octave { line = line.replacingFirst1954(":", with: " ad Laudes tantum:") }
                    } else if s >= 5, c < 2, !octave {
                        line = line.replacingFirst1954(":", with: " ad Laudes & Matutinum:")
                    }
                }
            } else if let transfered {
                comrank = 0
                if !evening, let moved = rank(transfered) { line = "Transfer: \(moved.title)" }
            } else {
                comrank = 0
            }
            // A saint's own commemoration section (`:611-620`).
            if line.isEmpty {
                let section = resolver.sectionExists(path: sname, section: "Commemoratio 2") ? "Commemoratio 2"
                    : resolver.sectionExists(path: sname, section: "Commemoratio") ? "Commemoratio" : nil
                if let section, var first = resolver.unresolvedBody(path: sname, section: section)?.first(where: { !$0.isEmpty }) {
                    if let match = first.firstMatch(of: /@([A-Za-z0-9\/\-]+?):/) {
                        first = "!Commemoratio " + resolver.resolve(path: String(match.1), section: "Officium")
                    }
                    if first.hasPrefix("!Commemoratio ") {
                        line = "Commemoratio: " + first.dropFirst("!Commemoratio ".count)
                        if s >= 5, section == "Commemoratio 2" { line = line.replacingFirst1954(":", with: " ad Laudes tantum:") }
                    }
                }
            }
            // The season's Scripture at Matins, or its name when nothing else is said
            // (`:622-656`).
            if hour == .matutinum || (line.isEmpty && !evening), s < 7, let trank {
                line = "Tempora: \(temporalTitle(tname, trank))"
                scriptura = tname
                let saintLectio = resolver.sectionExists(path: sname, section: "Lectio1")
                    && (!has(rule(sname), "Lectio1 Quad") || has(tname, #"Quad(\d|p3\-[3456])"#))
                // `officestring` reads a week after Pentecost from its monthday file from
                // August (`Tempora/083-1`), whose Scripture it is.
                var scripPath = tname
                if HourAssembler.participatesInMonthdayMerge(office: tname),
                    let key = Computus.monthday(day: day, month: month, year: year, tomorrow: tomorrow, modernStyle: false)
                {
                    let monthdayPath = rite.adjusted("Tempora/\(key)", latin: corpus)
                    if resolver.sectionExists(path: monthdayPath, section: "Lectio1") { scripPath = monthdayPath }
                }
                let scrip = resolver.resolve(path: scripPath, section: "Lectio1")
                if !saintLectio, resolver.sectionExists(path: scripPath, section: "Lectio1"), !has(scrip, "evangelii"),
                    !has(resolver.resolveRank(path: sname), ";;ex ") || has(rule(sname), "Lectio1 temp"),
                    let table = sanctoralCalendar.scriptureTransfer(day: day, month: month, year: year), !table.hasSuffix("~A"),
                    let first = table.split(separator: "~").first
                {
                    // DO's page head shows it at Matins only (`webdia.pl:988-996`).
                    let tsfile = rite.adjusted("Tempora/\(first)", latin: corpus)
                    if hour == .matutinum, tsfile != tname, let tsrank = scripturaTitle(tsfile) {
                        line += "\nScriptura ut in \(tsrank)"
                    }
                }
            }
            return OfficeName1954(line: line, sanctoral: true, winner: sname, scriptura: scriptura, comrank: comrank)
        }

        // The season wins (`:660-830`).
        let omits = has(rule(tname), "omit.*? commemoratio") || has(rule(tname), "No commemoratio")
        let laudesOnly: String
        if let srank, has(srank.title, "vigil"), !has(srank.title, "Epiph") {
            laudesOnly = has(weekName, "Adv|Quad[0-6]") || (weekName.hasPrefix("Quadp3") && dayOfWeek >= 4) || has(tTitle, "Quattuor Temporum Sept")
                ? " ad Missam tantum" : " ad Laudes tantum"
        } else {
            laudesOnly = ""
        }
        let lesserTempora = "infra octavam|Vigilia Pent|cinerum|majoris hebd"
        if has(tname, #"Epi1\-0a"#), hour == .laudes || (evening && !tomorrow && d.day != 12) {
            // the Epiphany is commemorated, with no line
            comrank = 5.6
        } else if let srank, s > 0, !omits {
            comrank = s
            let comm = srank.title.hasPrefix("In Commemoratione") ? "" : "Commemoratio:"
            line = "\(comm) \(srank.title)"
            if t >= 6 {
                if s < 4.2, s != 2.1, !has(tTitle, lesserTempora + "|in Octava|Albis|Quattuor Temporum Pentecostes"), !has(tname, "Adv|Quad") {
                    line = line.replacingFirst1954(":", with: " ad Laudes tantum:")
                }
            } else if !laudesOnly.isEmpty {
                line = line.replacingFirst1954(":", with: "\(laudesOnly):")
            } else if t >= 5, s < 2, !has(tTitle, lesserTempora + "|in Octava|Albis"), !has(tname, "Adv|Quad") {
                line = line.replacingFirst1954(":", with: " ad Laudes & Matutinum:")
            }
        } else if let next = entries.first, !omits, let cr = rank(next) {
            let c = cr.numericPrecedence
            comrank = c
            line = "Commemoratio: \(cr.title)"
            if t >= 6 {
                if c < 4.2, c != 2.1, !has(tTitle, lesserTempora) { line = line.replacingFirst1954(":", with: " ad Laudes tantum:") }
            } else if !laudesOnly.isEmpty {
                line = line.replacingFirst1954(":", with: "\(laudesOnly):")
            } else if t >= 5, c < 2, !has(tTitle, lesserTempora) {
                line = line.replacingFirst1954(":", with: " ad Laudes & Matutinum:")
            }
        } else if let transfered, !evening, let moved = rank(transfered) {
            line = "Transfer: \(moved.title)"
        }
        // `:811-827`: the Scripture read in its place.
        if line.isEmpty, let table = sanctoralCalendar.scriptureTransfer(day: day, month: month, year: year), !table.hasSuffix("~A"),
            let first = table.split(separator: "~").first, let tsrank = scripturaTitle(rite.adjusted("Tempora/\(first)", latin: corpus))
        {
            line = "Scriptura ut in: \(tsrank)"
        }
        return OfficeName1954(line: line, sanctoral: false, winner: tname, scriptura: scriptura, comrank: comrank)
    }

    /// `precedence()`'s clean-up (`:1680-1736`) of the line, for the winner's rule and the
    /// Scripture read under another office.
    func cleanedHeadLine1954(
        _ line: String, winner: String, scriptura: String?, day: Int, month: Int, year: Int, tomorrow: Bool
    ) -> String? {
        let resolver = SectionResolver(corpus: corpus, context: context)
        var line = line
        var scriptura = scriptura
        let winnerRule = resolver.sectionExists(path: winner, section: "Rule") ? resolver.resolve(path: winner, section: "Rule") : ""
        if winner.hasPrefix("Sancti"), winnerRule.range(of: "Tempora none", options: .caseInsensitive) != nil {
            line = ""
            scriptura = nil
        }
        if line.isEmpty, let scriptura, !scriptura.isEmpty, scriptura.range(of: "Nat0[12345]", options: .regularExpression) == nil,
            let r = OfficeRank(rankFieldValue: resolver.resolveRank(path: scriptura))
        {
            line = "Scriptura: \(r.title)" + HourAssembler.monthdayTitleSuffix(
                office: scriptura, day: day, month: month, year: year, tomorrow: tomorrow, modernStyle: false
            )
        }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The line under the title from Matins to None under 1954.
    func headLine1954(for hour: CanonicalHour, day: Int, month: Int, year: Int) -> String? {
        guard let name = officeName1954(day: day, month: month, year: year, tomorrow: false, hour: hour) else { return nil }
        return cleanedHeadLine1954(name.line, winner: name.winner, scriptura: name.scriptura, day: day, month: month, year: year, tomorrow: false)
    }

    /// DO's line at Vespers before 1955: the day's or the next day's own line, then the
    /// concurrence note (`horascommon.pl:1007-1330`), as `divinoAfflatuVespers` decided it.
    func vespersHeadLine1954(day: Int, month: Int, year: Int, vespers da: DivinoAfflatuVespers) -> String? {
        let today = officeName1954(day: day, month: month, year: year, tomorrow: false, hour: .vesperae)
        let tomorrow = officeName1954(day: day, month: month, year: year, tomorrow: true, hour: .vesperae)
        var todayLine = today?.line ?? ""
        let tomorrowLine = tomorrow?.line ?? ""
        func title(_ office: OccurrenceResult?, tomorrow: Bool) -> String {
            guard let office else { return "" }
            return office.winningRank.title + HourAssembler.monthdayTitleSuffix(
                office: office.winningPath, day: day, month: month, year: year, tomorrow: tomorrow, modernStyle: false
            )
        }
        func joined(_ a: String, _ b: String) -> String { a.isEmpty ? b : "\(a)\n\(b)" }
        let line: String
        switch da.head {
        case .none:
            line = todayLine
        case .occurrent(let sanctoral, let comrank, let threshold, let nihil):
            // `:1008-1062`, with DO's own `$comrank` for tomorrow (`$ccomrank`).
            let ccomrank = tomorrow?.comrank ?? 0
            if ccomrank >= threshold, ccomrank != 1.5 {
                line = joined(tomorrowLine, "Vespera de Officio occurente, Commemoratio Sanctorum crastinorum tantum")
                break
            }
            if nihil {
                line = joined(todayLine, sanctoral ? "Vespera de Officio occurente; nihil de sequenti" : "Vespera de Tempore occurente; nihil de sequenti")
                break
            }
            let keep = todayLine.range(of: "Dominica|Advent|Quadr|Pass|Asc", options: [.regularExpression, .caseInsensitive]) != nil
                || (comrank >= 2.1 && todayLine.range(of: "ad Laudes|Rogatio", options: [.regularExpression, .caseInsensitive]) == nil)
            if !keep { todayLine = "" }
            line = joined(todayLine, sanctoral ? "Vespera de Officio occurente" : "Vespera de Tempore occurente")
        case .temporaSequenti(let hodie):
            if let hodie {
                line = joined(todayLine, "Vespera de sequenti; Commemoratio Sanctorum \(hodie)")
            } else {
                line = joined(tomorrowLine, "Vespera de sequenti.")
            }
        case .temporaPraecedenti:
            line = joined(todayLine, "Vespera de Tempore præcedenti; nihil de sequenti")
        case .praecedentiNihil:
            line = joined(todayLine, "Vespera de præcedenti; nihil de sequenti")
        case .sequenti(let privileged):
            line = joined(tomorrowLine, privileged ? "Vespera de sequenti; commemoratio de off. priv. tantum" : "Vespera de sequenti; nihil de præcedenti")
        case .sequentiDominica:
            line = "Commemoratio: \(title(da.today, tomorrow: false))\nVespera de sequenti; commemoratio de præcedenti Dominica"
        case .praecedentiCommSequenti(let sunday):
            line = "Commemoratio: \(title(da.tomorrow, tomorrow: true))\nVespera de præcedenti; commemoratio de sequenti" + (sunday ? " Dominica" : "")
        case .aCapitulo:
            line = "Commemoratio: \(title(da.today, tomorrow: false))\nA capitulo de sequenti; commemoratio de præcedenti"
        case .sequentiCommPraecedenti:
            line = "Commemoratio: \(title(da.today, tomorrow: false))\nVespera de sequenti; commemoratio de præcedenti"
        }
        let winner = da.office.winningPath
        let scriptura = da.isFirstVespers ? tomorrow?.scriptura : today?.scriptura
        return cleanedHeadLine1954(line, winner: winner, scriptura: scriptura, day: day, month: month, year: year, tomorrow: da.isFirstVespers)
    }
}

extension String {
    fileprivate func replacingFirst1954(_ target: String, with replacement: String) -> String {
        guard let range = range(of: target) else { return self }
        return replacingCharacters(in: range, with: replacement)
    }
}
