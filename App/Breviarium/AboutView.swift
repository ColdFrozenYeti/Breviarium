import SwiftUI

/// `CLAUDE.md`'s About screen requirement: "Include the MIT notice on the About screen."
/// The licence text is reproduced verbatim from `data/divinum-officium/LICENSE` (the
/// pinned commit `data/SOURCE.md` records) rather than read at runtime, since the
/// submodule checkout itself never ships inside the app bundle -- only the compiled data
/// file does.
struct AboutView: View {
    @Environment(\.theme) private var theme
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Breviarium")
                        .font(.title2.bold())
                    Text("The traditional Divine Office: the Roman office per the 1960 rubrics or, as it stood in 1954, the Divino Afflatu rubrics, the Dominican office of 1962, and Ambrosian Compline of 1957.")
                        .foregroundStyle(theme.chrome)
                }
                .padding(.vertical, 4)
            }

            // The app's own licence (decided 6 October 2026, `NOTICE.md`).
            Section("Licence") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Breviarium is free software, licensed under the GNU General Public License, version 3 or any later version. You may share and change it; any version you distribute must remain free, with its source.")
                    Text("Copyright © 2026 Eduardo Pavone. Source: github.com/ColdFrozenYeti/Breviarium")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                }
                .padding(.vertical, 4)
            }

            Section("Text source") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Latin and English texts are drawn from Divinum Officium.")
                    // Plain text, not a tappable Link -- CLAUDE.md's "fully offline, no
                    // network calls of any kind" is strict enough that this stays inert
                    // rather than handing off to a browser, even though nothing in the
                    // app itself would be making the request.
                    Text("github.com/DivinumOfficium/divinum-officium")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                    Text("Pinned commit: 126a07f91ede04664108abb6fb20ace3f4de14b9")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                }
                .padding(.vertical, 4)
            }

            // Beta 6: the Ambrosian Compline's source, used with its owners' permission
            // (`NOTICE.md`; asked for by the user, 9 October 2026).
            Section("Ambrosian source") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Completorium Ambrosianum is transcribed from Church of Ambrose's digitisation of the 1957 Breviarium Ambrosianum (Ad Completorium Quotidianum iuxta ritum Sanctæ Ecclesiæ Mediolanensis, Milan 2025), and the Ambrosian calendar from their scans of the 1954 Missale Ambrosianum, with spelling normalised and misprints corrected.")
                    Text("Published under CC BY-NC-ND 4.0, and included in Breviarium with the permission of its owners. This transcription is not covered by Breviarium's licence: it may be shared only as part of Breviarium or under Church of Ambrose's own licence.")
                    Text("mrchurch.it")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                }
                .padding(.vertical, 4)
            }

            // The bundled typefaces (1.2, two more since), whose licence (OFL) asks for its
            // notice.
            Section("Fonts") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("IBM Plex Mono: Copyright © 2017 IBM Corp., with Reserved Font Name \"Plex\".")
                    Text("Comic Neue: Copyright 2014 The Comic Neue Project Authors.")
                    Text("Gentium Book Plus: Copyright (c) 2003-2022 SIL International, with Reserved Font Names \"Gentium\" and \"SIL\".")
                    Text("Source Sans 3: Copyright 2010-2024 Adobe, with Reserved Font Name \"Source\". Source is a trademark of Adobe in the United States and/or other countries.")
                    Text("All four are licensed under the SIL Open Font License, version 1.1, whose full text ships inside the app with each font.")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                }
                .padding(.vertical, 4)
            }

            // The app icons (sources confirmed 2026-10-11): the Gutenberg pair's source image
            // is CC BY 2.0, which asks for its credit wherever the icons are distributed;
            // Thea's (1.7) is CC BY-SA 4.0, which also asks that the icon keep that licence.
            Section("App icons") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The app icons are Eduardo Pavone's designs, made from images on Wikisource and Wikimedia Commons. All are public domain but the Gutenberg pair and Thea.")
                    Text("Gutenberg and Gutenberg (mono): adapted from an image by the Biblioteca General Antonio Machado, licensed under Creative Commons Attribution 2.0 Generic (CC BY 2.0).")
                    Text("creativecommons.org/licenses/by/2.0")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                    Text("Thea: adapted (the initial B, redrawn and recoloured) from the Psalter of Hanuš from Kolovrat, National Library of the Czech Republic, Osek 71, f. 2v, image provided by Manuscriptorium, licensed under Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0). The Thea icon is shared under the same licence.")
                    Text("creativecommons.org/licenses/by-sa/4.0")
                        .font(.footnote)
                        .foregroundStyle(theme.chrome)
                }
                .padding(.vertical, 4)
            }

            Section("Divinum Officium licence") {
                Text(Self.divinumOfficiumLicenseText)
                    .font(.footnote)
                    .foregroundStyle(theme.chrome)
                    .padding(.vertical, 4)
            }
        }
        .navigationTitle("About")
    }

    private static let divinumOfficiumLicenseText = """
        MIT License

        Copyright (c) 2026 Divinum Officium

        Permission is hereby granted, free of charge, to any person obtaining a copy \
        of this software and associated documentation files (the "Software"), to deal \
        in the Software without restriction, including without limitation the rights \
        to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
        copies of the Software, and to permit persons to whom the Software is \
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all \
        copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
        IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
        FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
        LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
        SOFTWARE.
        """
}

#Preview {
    NavigationStack {
        AboutView()
    }
    .preferredColorScheme(.dark)
}
