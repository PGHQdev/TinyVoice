import Foundation

var failures = 0
func check<T: Equatable>(_ got: T, _ want: T, line: Int = #line) {
    if got != want { failures += 1; print("Tests/main.swift:\(line): got \(got), want \(want)") }
}

// Text
for (raw, want) in [
    ("Um, I think so.", "I think so."),
    ("Um uh so we go.", "So we go."),
    ("It works. Uh, mostly.", "It works. Mostly."),
    ("I went, uh, home.", "I went home."),
    ("We are done um.", "We are done."),
    ("Um.", ""),
    ("Uh-huh, the umbrella hummed.", "Uh-huh, the umbrella hummed."),
    ("I I think the the plan is to to ship.", "I think the plan is to ship."),
    ("I know that that is what it is is fine.", "I know that that is what it is is fine."),
    ("I always am...", "I always am."),
    ("One.\n\nTwo.", "One.\n\nTwo."),
    ("iPhone sales, um, grew.", "iPhone sales grew."),
    ("Um, iPhone sales grew.", "iPhone sales grew."),
    ("Plan A, a good one.", "Plan A, a good one."),
    ("Add it to to-do list.", "Add it to to-do list."),
    ("Ask I, i.e. the author.", "Ask I, i.e. the author."),
    ("Vitamin A a day.", "Vitamin A a day."),
    ("It is 5 um wide.", "It is 5 um wide."),
    ("The the plan is a a start.", "The plan is a start."),
    ("", ""),
] { check(TextCleaner.clean(raw), want) }

// Spoken commands
for (raw, want) in [
    ("Dear team, new line, thanks for the notes.", "Dear team\nThanks for the notes."),
    ("First point, new paragraph, second point.", "First point\n\nSecond point."),
    ("First point. New paragraph. Second point.", "First point.\n\nSecond point."),
    ("We launched a new line of products today.", "We launched a new line of products today."),
    ("Please write a new paragraph about dogs.", "Please write a new paragraph about dogs."),
    ("You should scratch that car with a key.", "You should scratch that car with a key."),
    ("Meet me on Monday, scratch that, meet me on Tuesday.", "Meet me on Tuesday."),
    ("I like it. Meet me on Monday, scratch that, meet me on Tuesday.", "I like it. Meet me on Tuesday."),
    ("We use 3.5 now, scratch that, we use 4.", "We use 4."),
    ("Buy milk, new line, buy eggs, scratch that, buy tea.", "Buy milk\nBuy tea."),
    ("One. Two. Scratch that. Three.", "One. Three."),
    ("One, new line, new line, two.", "One\n\nTwo."),
    ("Send it to Bob, scratch that.", ""),
    ("Buy it, new line, iPhone sales grew.", "Buy it\niPhone sales grew."),
    ("New line.", "\n"),
    ("Scratch that.", ""),
    ("Dear team, um, new line, thanks.", "Dear team\nThanks."),
    ("Dear team, new line, um, thanks.", "Dear team\nThanks."),
    ("Buy milk, scratch that, uh, buy tea.", "Buy tea."),
    ("Keep this, new line, scratch that.", "Keep this"),
    ("Keep this. New paragraph. Scratch that. Next.", "Keep this. Next."),
    ("One. Two, new line, three, scratch that, four.", "One. Two\nFour."),
    ("I met Dr. Smith today, scratch that, I met Jones.", "I met Jones."),
    ("I like fruit, e.g. apples, scratch that, I like tea.", "I like tea."),
    ("The U.S. Army came, scratch that, they left.", "The U.S. They left."), // in doubt, keep
    ("He said \"go.\" Then left, scratch that.", "He said \"go.\""),
    ("Use this, new line, macOS works.", "Use this\nmacOS works."),
    ("Fruit, new line, e.g. apples.", "Fruit\ne.g. apples."),
    ("Dear team, um new line, thanks.", "Dear team\nThanks."),
    ("Um new line, hello.", "\nHello."),
    ("Keep this sentence. iPhone sales fell, scratch that.", "Keep this sentence."),
    ("Ship it today. macOS is next, scratch that.", "Ship it today."),
    ("I live in the U.S. Call me, scratch that.", "I live in the U.S."),
    ("Meet at 5 p.m. Bring food, scratch that.", "Meet at 5 p.m."),
    ("I live on Main St. Call me, scratch that.", "I live on Main St."),
    ("I saw Mt. Fuji, scratch that, Kyoto.", "Kyoto."),
    ("New line, scratch that, hello.", "Hello."),
    ("Keep this, new line, scratch that, and more.", "Keep this and more."),
    ("Hello, new line, well... maybe.", "Hello\nWell... maybe."),
    ("Meet Monday, scratch that, so... Tuesday.", "So... Tuesday."),
    ("Scratch that, scratch that, new line, scratch that.", ""),
] { check(TextCleaner.clean(raw), want) }
check(TextCleaner.clean("One, new line, two.", commands: false), "One, new line, two.")

// Languages
check(TextCleaner.clean("Um acht, new line, die die Frau.", language: "de"), "Um acht, new line, die die Frau.")
check(TextCleaner.clean("私は京子です。", dictionary: .init(parsing: "京子 -> 恭子"), language: "ja"), "私は恭子です。")
check(TextCleaner.clean("Grüße an Ute, Uteno.", dictionary: .init(parsing: "ute -> UTE"), language: "de"), "Grüße an UTE, Uteno.")
check(Set(Language.all.map(\.code)).count, Language.all.count)
check(Language.all.filter { Language.checksums[$0.pack]?.count != 64 }.map(\.name), [])
check(Language.withoutSpaces.filter { Language.named($0) == nil }, [])

let dictionary = PersonalDictionary(parsing: "# note\nSupabase\n\nsuper base -> Supabase\nmy email -> a$1@b.co\n -> x\n")
check(dictionary.vocabulary, ["Supabase"])
check(dictionary.replacements.count, 2)
check(TextCleaner.clean("Super  base has my email, my emails.", dictionary: dictionary), "Supabase has a$1@b.co, my emails.")

// Dictionary edits
let file = "# note\nHono\nsuper base -> Supabase\n"
check(PersonalDictionary.entries(in: file), ["Hono", "super base -> Supabase"])
check(PersonalDictionary.adding("Super Base -> SupaBase", to: file), "# note\nHono\nSuper Base -> SupaBase\n")
check(PersonalDictionary.adding("Bun", to: ""), "Bun\n")
check(PersonalDictionary.removing("Hono", from: file), "# note\nsuper base -> Supabase\n")

check(PersonalDictionary.adding("C", to: "# c\r\nA\r\nB\r\n"), "# c\nA\nB\nC\n")
let latin = FileManager.default.temporaryDirectory.appendingPathComponent("tinyvoice-\(UUID()).txt")
check(try PersonalDictionary.read(latin), "")
try Data([0x63, 0xE9, 0x0A]).write(to: latin)
check((try? PersonalDictionary.read(latin)) == nil, true)
try FileManager.default.removeItem(at: latin)

// Corrections
func rules(_ a: String, _ b: String) -> [String] { Correction.rules(from: a, to: b).map(\.line) }
check(rules("Ask Sidhar tha, now.", "Ask Siddhartha, now."), ["Sidhar tha -> Siddhartha"])
check(rules("On tailscale and super base.", "On Tailscale and Supabase."), ["tailscale -> Tailscale", "super base -> Supabase"])
check(rules("We ship.", "We ship!"), [])
check(rules("We ship.", "We ship today."), [])
check(rules("We really ship.", "We ship."), [])
check(rules("one two three four", "five six seven eight"), [])
check(rules("", "a"), [])
check(rules("use dot net now", "use .NET now"), ["dot net -> .NET"])
check(rules("call #1 now", "call #2 now"), [])
check(Correction.rules(from: "It works. the end and then we use tailscale", to: "It works. The end. Then we use Tailscale")
    .map { "\($0.line) \($0.looksLikeName)" }, ["the -> The false", "and then -> Then false", "tailscale -> Tailscale true"])
check(Correction.rules(from: "a plan", to: "the plan").map(\.looksLikeName), [false])
check(Correction.rules(from: "On super base", to: "On Supabase").map(\.looksLikeName), [true])

// History
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinyvoice-\(UUID())")
let store = folder.appendingPathComponent("history.json")
let h = History(url: store)
try h.add("first", app: "Notes", save: true)
try h.add("private", app: nil, save: false)
try h.add("second", app: nil, save: true)
check(h.entries.map(\.text), ["second", "private", "first"])
check(History(url: store).entries.map(\.text), ["second", "first"])
check(try FileManager.default.attributesOfItem(atPath: store.path)[.posixPermissions] as? Int, 0o600)
try h.update(h.entries[2].id, text: "fixed")
try h.delete(h.entries[0].id)
check(History(url: store).entries.map(\.text), ["fixed"])
for i in 0..<5 { try h.add("\(i)", app: nil, save: true) }
try h.clear()
check(History(url: store).entries.count, 0)
try h.add("keep", app: nil, save: true)
for i in 0..<1100 { try h.add("\(i)", app: nil, save: false) }
check(h.entries.count, 1001)
try h.delete(h.entries[0].id)
check(History(url: store).entries.map(\.text), ["keep"])
try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: store.path)
let blocked = History(url: store)
check((try? blocked.add("new", app: nil, save: true)) == nil, true)
try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: store.path)
check(History(url: store).entries.map(\.text), ["keep"])
for i in 0..<1005 { try h.add("s\(i)", app: nil, save: true) }
check(History(url: store).entries.count, 1000)
check(History(url: store).entries[0].text, "s1004")
try Data("broken".utf8).write(to: store)
check(History(url: store).entries.count, 0)
check(try String(contentsOf: store.appendingPathExtension("damaged"), encoding: .utf8), "broken")
try FileManager.default.removeItem(at: folder)

// Keys
var d = HoldDetector()
check(d.press(at: 0), .start)
check(d.release(at: 1), .finish)
check(d.press(at: 2), .start)
check(d.release(at: 2.1), .cancel)
check(d.press(at: 2.3), .start)
check(d.release(at: 2.4), .lock)
check(d.otherKey(), .none)
check(d.press(at: 9), .finish)
check(d.release(at: 9.1), .none)
check(d.press(at: 20), .start)
check(d.otherKey(), .cancel)
check(d.release(at: 21), .none)
check(d.escape(), .none)
check(d.press(at: 30), .start)
check(d.escape(), .cancel)
check(d.release(at: 31), .none)
check(d.press(at: 40), .start)
check(d.release(at: 40.1), .cancel)
check(d.press(at: 42), .start)
check(d.release(at: 42.1), .cancel)

// Updates
check(Updater.isNewer("0.10.0", than: "0.9.1"), true)
check(Updater.isNewer("1.0.0", than: "0.9.9"), true)
check(Updater.isNewer("0.2.0", than: "0.2.0"), false)
check(Updater.isNewer("0.1.9", than: "0.2.0"), false)

print(failures == 0 ? "All tests pass" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
