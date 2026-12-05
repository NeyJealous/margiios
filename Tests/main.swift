import Foundation

func check(_ pass: @autoclosure () -> Bool, _ why: String) {
    guard pass() else { fatalError(why) }
    print("PASS \(why)")
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let tale = try Tale(root: root)
let road = tale.road
let start = 20_000
func fresh() -> Journey {
    var w = Journey(start: start, startsAt: nil)
    w.firstQuota = 13_500
    return w
}
func walk(_ w: inout Journey, _ n: Int, _ offset: Int, dawn: Int = 0, dusk: Int = 0) {
    w.record(Walk(total: n, beforeSeven: dawn, afterNine: dusk), on: start + offset)
    w.tick(start + offset, road: road)
}
check(road.count == 31 && road.map(\.length).reduce(0,+) == 2_730_000, "upstream road")
check(tale.stages.count == 31 && tale.discoveries.count == 60, "all story stages and discoveries present")
var w = fresh()
for (i, n) in [12000,12000,12000,9000,10000].enumerated() { walk(&w,n,i) }
let gate = w.progress(start + 4, road: road)
check(gate.atGate && gate.bank == 10_000 && gate.walked == 45_000, "Charon holds banked steps")
let gatedPages = tale.pages(gate, w, english: false)
check(gatedPages.contains { $0.id == "h0:GATE:0" } && !gatedPages.contains { $0.id == "h0:PASS:0" }, "gate page before pass")
walk(&w,14000,5)
let next = w.progress(start + 5, road: road)
check(next.stage == 1 && next.position == 24_000 && next.bank == 0, "Charon releases banked steps")
check(tale.pages(next, w, english: false).contains { $0.id == "h0:PASS:0" }, "pass page opens after success")
check(w.found[0] != nil, "first drollery on passing the guardian")

w = fresh()
for (i,n) in [8000,10000,300,12000,10000,9000,11000].enumerated() { walk(&w,n,i) }
check(w.quota(start + 7) == 9000, "adaptive quota rounds correctly")
let frozen = w.quota(start + 5)
walk(&w,20000,0)
w.tick(start + 7, road: road)
check(w.quota(start + 5) == frozen, "historical quota stays fixed")
w.record(Walk(total: 14000), on: start)
check(w.walk(start).total == 20000, "lower cumulative read cannot erase or duplicate steps")

w = fresh()
w.indulgences = 1
for (i,n) in [14000,14000,1000,14000].enumerated() { walk(&w,n,i) }
check(w.indulgences == 0 && w.covered.contains(start+2) && w.streak(start+3) == 3, "indulgence preserves streak")
w = fresh()
walk(&w,14000,0,dawn: 2_000)
check(w.trialCount(road[5],start).0 == 2000 && w.trialCount(road[8],start).0 == 0, "dawn and dusk windows separate")
check(!w.trialMet(road[4], from: start, through: start), "week cannot pass on first day")

w = fresh()
for i in 0..<4 { walk(&w,14000,i) }
walk(&w,2000,4)
var day = 5
while !w.progress(start+day-1, road: road).atGate && day < 40 {
    walk(&w,day%2 == 0 ? 20000 : 4000,day)
    day += 1
}
check(w.progress(start+day-1,road:road).stage == 1, "Minos needs consecutive days")
let oldBalance = w.balance(start+day-1)
w.pay(start+day-1,road:road)
check(w.progress(start+day-1,road:road).passed[1]?.bribed == true && w.balance(start+day-1) == oldBalance-3, "bribe costs exactly three branches")
w.pay(start+day-1,road:road)
check(w.balance(start+day-1) == oldBalance-3, "cannot bribe again after passing")
let restored = try Journey.restore(JSONEncoder().encode(Backup(journey:w)),today:start+day, tale:tale,english:false)
check(restored.spent == 3 && restored.bribes["h1"] != nil, "native backup round trip")
let android = #"{"start":20000,"days":{"20000":{"phone":5000,"health":9000,"hh":[2000]}},"settings":{"female":true},"found":{"d31":20000}}"#
let imported = try Journey.restore(Data(android.utf8),today: start+1,tale:tale,english:false)
check(imported.walk(start).total == 9000 && imported.walk(start).beforeSix == 2000 && imported.female, "Android JSON uses larger source and imports hours and settings")
check(imported.found[31] == start && imported.phoneFrom == start+2, "Android import retains discoveries and does not double count new device")
let invalid = #"{"start":9223372036854775807}"#
check((try? Journey.restore(Data(invalid.utf8),today:start+1,tale:tale,english:false)) == nil, "invalid save rejected")
check(Tale.gender("Он {прошёл|прошла} {sin}", female: true) == "Он прошла {sin}", "hero variants retain unrelated placeholders")
let tz = TimeZone(identifier:"America/New_York")!
let local = LocalDay.calendar(timeZone:tz)
let spring = LocalDay.parse("2026-03-08")!
let a = LocalDay.start(spring, using:local)!
let b = LocalDay.start(spring+1,using:local)!
check(b.timeIntervalSince(a) == 23*3600 && LocalDay.id(b,using:local) == spring+1, "spring DST uses calendar days, not 24-hour timestamps")
let fall = LocalDay.parse("2026-11-01")!
check(LocalDay.start(fall+1,using:local)!.timeIntervalSince(LocalDay.start(fall,using:local)!) == 25*3600, "fall DST is a 25-hour local day")
w = fresh()
for d in 0..<240 {
    if w.progress(start+d-1,road:road).finished != nil { break }
    let p = w.progress(start+d-1,road:road)
    let quota = w.quota(start+d)
    var need = 0
    if p.atGate {
        let s = road[p.stage]
        if s.trial == "Day" || s.trial == "Streak" {
            let ratio = (s.trial == "Day" ? s.args.first : s.args.dropFirst().first) ?? 1
            need = Int(Double(quota) * ratio / 100) * 100 + 100
        }
    }
    walk(&w, max(15000,need), d,dawn:2500,dusk:3000)
}
let complete = w.progress(start+240,road:road)
check(complete.stage == 31 && complete.walked == 2_730_000 && (170...215).contains((complete.finished ?? 0)-start+1), "full walk through all 31 stages")
let roles = tale.crimes
check(!roles.isEmpty, "crime file is loaded")
w.crime = roles.last!.id
w.female = true
let ending = tale.pages(complete, w, english: true)
let crime = Tale.gender(roles.last!.line.en, female: true)
let expected = crime.prefix(1).uppercased() + String(crime.dropFirst())
check(ending.filter { $0.id.hasSuffix("GATE:0") }.contains { $0.text.contains(expected) }, "chosen charge is spoken in the final gate")
check(ending.allSatisfy { !["{sin}", "{crime}", "{verdict}", "{coda}"].contains(where: $0.text.contains) }, "all story tokens resolved at completion")
