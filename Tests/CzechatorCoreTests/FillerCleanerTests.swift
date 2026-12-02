import Testing

@testable import CzechatorCore

private let cases: [(String, String)] = [
    ("Ehm zítra přijdu.", "Zítra přijdu."),
    ("Ehm, zítra přijdu.", "Zítra přijdu."),
    ("Řekl, ehm, že přijde.", "Řekl, že přijde."),
    ("Půjdu, ehm, zítra.", "Půjdu, zítra."),  // pinned trade-off of rule 2
    ("Přijdu zítra, ehm.", "Přijdu zítra."),
    ("Přijdu. Hmm, nevím.", "Přijdu. Nevím."),
    ("To je EHM dobré.", "To je dobré."),
    ("Bylo to jako že dobré.", "Bylo to dobré."),  // multi-word filler
    ("Ehmota a hmyz zůstanou.", "Ehmota a hmyz zůstanou."),  // whole words only
    ("Eh hm eee.", ""),  // only fillers -> empty
    ("První řádek ehm\nDruhý řádek", "První řádek\nDruhý řádek"),
    ("Žádná berlička.", "Žádná berlička."),
    ("Ehm. Zítra", "Zítra"),
    ("Přijdu zítra. Ehm.", "Přijdu zítra."),
    ("Přijdu. Ehm. Pak půjdu.", "Přijdu. Pak půjdu."),
    ("Hmm. Nevím.", "Nevím."),
    ("ehm Praha je hezká.", "Praha je hezká."),  // rule 4 only ever raises case
    ("Přijdu. hm Praha.", "Přijdu. Praha."),
    ("To je hm-hm dobré.", "To je - dobré."),  // pinned: see Known limitations
    ("Čas 10 : 30,\tpak", "Čas 10 : 30,\tpak"),  // no filler: byte-identical
]

@Test(arguments: cases)
func cleansFillers(input: String, expected: String) {
    let cleaner = FillerCleaner(fillers: ["ehm", "eh", "hm", "hmm", "eee", "jako že"])
    #expect(cleaner.clean(input) == expected)
}

@Test func foldsDiacriticsInTheList() {
    #expect(FillerCleaner(fillers: ["éhm"]).clean("To je ehm dobré.") == "To je dobré.")
}
