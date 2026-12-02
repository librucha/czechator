/// Every user-facing string in one place. The core speaks Czech to the user
/// and English to the compiler.
public enum ErrorMessages {

    /// Shown in the menu and in the settings window when the double-tap trigger
    /// is selected but the permission that makes it possible has not been
    /// granted.
    public static let accessibilityRequired =
        "Dvojí stisk potřebuje oprávnění Zpřístupnění (Accessibility), "
        + "aby mohl číst stisky kláves. Bez něj se zkratka nespustí."

    public static func describe(_ error: any Error) -> String {
        switch error {
        case let error as PipelineError:
            return describe(error)
        case let error as ClipboardError:
            return describe(error)
        case let error as SecretError:
            return describe(error)
        case let error as ConfigError:
            return describe(error)
        case let error as DictationConfigError:
            return describe(error)
        case let error as TranscriptionFailure:
            return describe(error)
        case let error as QualityError:
            return describe(error)
        case let error as QualityFixtureError:
            return describe(error)
        default:
            return String(describing: error)
        }
    }

    static func describe(_ error: PipelineError) -> String {
        switch error {
        case .noText:
            return "Ve schránce není text."
        case .unparsableStructure:
            return "Text vypadá jako konfigurace nebo strukturovaná data, ale nejde přečíst. "
                + "Neopravuji ho, aby se z klíčů a značek nestal opravovaný text."
        case .inputTooLarge(let bytes, let limit):
            return "Vstup má \(bytes) B, limit je \(limit) B."
        case .providerFailed(let failure):
            return "Model neodpověděl: \(describe(failure))"
        case .verificationFailed(let count):
            return "Výsledek neprošel kontrolou (\(count) \(segmentWord(count))). "
                + "Schránka zůstala beze změny."
        }
    }

    static func describe(_ failure: ProviderFailure) -> String {
        switch failure {
        case .unreachable:
            return "nepodařilo se k němu připojit."
        case .unauthorized:
            return "odmítl přihlašovací klíč."
        case .http(let status):
            return "vrátil chybu HTTP \(status)."
        case .unparsableResponse:
            return "vrátil odpověď, kterou nešlo zpracovat."
        }
    }

    static func describe(_ error: ClipboardError) -> String {
        switch error {
        case .empty, .noTextRepresentation:
            return "Ve schránce není text."
        case .unsupportedFormat(let name):
            return "Formát \(name) zatím neumím."
        }
    }

    static func describe(_ error: SecretError) -> String {
        switch error {
        case .notFound(let name):
            return "Nepodařilo se načíst klíč: \(name)."
        case .unsupported(let kind):
            return "Zdroj tajemství \(kind) není v tomto prostředí dostupný."
        }
    }

    static func describe(_ error: ConfigError) -> String {
        switch error {
        case .serializationFailed:
            return "Konfiguraci se nepodařilo zapsat."
        case .unknownActiveProfile(let name):
            return "Konfigurace odkazuje na profil \(name), který v ní není."
        case .invalidEndpoint(let profile, let value):
            return "Profil \(profile) má neplatnou adresu: \(value). "
                + "Očekává se http:// nebo https:// včetně hostitele."
        case .invalidDictionaryRule(let from, .differsBeyondDiacritics):
            return "Pravidlo slovníku „\(from)“ mění víc než diakritiku. "
                + "Czechator smí měnit jen háčky a čárky."
        case .invalidDictionaryRule(_, .empty):
            return "Pravidlo slovníku je prázdné."
        case .invalidDictionaryRule(let from, .multiline):
            return "Pravidlo slovníku „\(from)“ obsahuje nový řádek; "
                + "pravidlo platí jen v rámci jednoho řádku."
        case .duplicateDictionaryRule(let from):
            return "Pravidlo slovníku „\(from)“ je ve slovníku dvakrát "
                + "(bez ohledu na diakritiku a velikost písmen)."
        }
    }

    public static func describe(_ error: DictationConfigError) -> String {
        switch error {
        case .unknownTranscriber(let value):
            return "Sekce dictation: neznámý přepis „\(value)“. Povolená hodnota: apple. "
                + "Diktování je vypnuté."
        case .emptyLocale:
            return "Sekce dictation: locale je prázdné. Diktování je vypnuté."
        case .emptyFiller:
            return "Sekce dictation: fillers obsahuje prázdné slovo. Diktování je vypnuté."
        case .malformed(let path):
            return "Sekce dictation: neplatná hodnota u „\(path)“. Diktování je vypnuté."
        }
    }

    public static func describe(_ failure: TranscriptionFailure) -> String {
        switch failure {
        case .microphoneDenied:
            return "Czechator nemá přístup k mikrofonu. Povolte ho v Nastavení systému."
        case .speechRecognitionDenied:
            return "Czechator nemá oprávnění k rozpoznávání řeči. Povolte ho v Nastavení systému."
        case .localeUnsupported(let locale):
            return "Diktování nepodporuje jazyk \(locale)."
        case .assetsInstalling:
            return "Stahují se česká jazyková data pro diktování. Zkuste to za chvíli."
        case .unsupportedSystem:
            return "Diktování vyžaduje macOS 26 nebo novější."
        case .serviceUnavailable:
            return "Služba pro přepis řeči není dostupná."
        case .recognitionFailed:
            return "Řeč se nepodařilo přepsat."
        }
    }

    static func describe(_ error: QualityError) -> String {
        switch error {
        case .measurementInvalid(let sample, let reason):
            return "Měření skončilo u vzorku „\(sample)“. \(describe(reason)) "
                + "Naměřená čísla by neříkala nic o modelu, tak žádná nevypisuji."
        }
    }

    static func describe(_ error: QualityFixtureError) -> String {
        switch error {
        case .missingReference(let sample):
            return "Vzorek „\(sample)“ nemá vedle sebe soubor .want s referencí. "
                + "Bez ní není s čím výsledek porovnat."
        case .missingInput(let sample):
            return "K referenci „\(sample).want“ chybí vstup .in. "
                + "Vzorek by se tiše neměřil a zlomek v tabulce by byl menší, "
                + "aniž by to přiznal."
        case .unreadableDirectory(let path):
            return "Adresář se vzorky nejde přečíst: \(path)."
        case .emptySet(let path):
            return "Adresář \(path) neobsahuje žádnou dvojici .in/.want. "
                + "Měření by vypsalo tabulku samých nul, která vypadá jako verdikt."
        }
    }

    static func segmentWord(_ count: Int) -> String {
        switch count {
        case 1: return "vadný segment"
        case 2...4: return "vadné segmenty"
        default: return "vadných segmentů"
        }
    }
}
