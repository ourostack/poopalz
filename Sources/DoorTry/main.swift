import Door
let script: [(String, String)] = [
    ("sync", "job 1 get"),
    ("log b", ""),
    ("answer 1 c", "job 2 put a,b,c"),
    ("log d", ""),
    ("sync", ""),
    ("answer 2 !409", "job 3 get"),
    ("answer 3 c,e", "job 4 put a,b,c,d,e"),
    ("log f", ""),
    ("answer 4 ok", "status saved a,b,c,d,e,f\njob 5 get"),
    ("answer 5 a,b,c,d,e", "job 6 put a,b,c,d,e,f"),
    ("answer 6 ok", "status saved a,b,c,d,e,f"),
    ("many 1000", "sum 499500"),
    ("sync", "job 7 get"),
    ("signout", ""),
    ("answer 7 z", "status stopped"),
    ("answer 7 z", "late 7")
]
var wrong = 0
for (line, want) in script { let got = door(line); if got != want { wrong += 1; print("DOOR wrong: \(line) gave \(got) and not \(want)") } }
print("DOOR \(script.count - wrong) of \(script.count) right, Int is \(Int.bitWidth) bits")
