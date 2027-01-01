import runpy
runpy.run_path("leaves.py")
p = "Poopalz/Features/Wheel/WheelScreen.swift"
s = open(p).read()
def r(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a)
    s = s.replace(a, b)
r("            sending.wrappedValue = false\n            // Once the loo", "            // Once the loo")
r("            let result = await model.drop(type, to: audience, says: says)\n", "            let result = await model.drop(type, to: audience, says: says)\n            sending.wrappedValue = false\n")
r("        } else if case .closed = posture, model.unasked == nil || model.feed.first?.mine != true {\n            .newest(model.feed.first)\n", "")
r("            if foot.waiting > 0 {", "            if case .closed = posture { CoverStrip(item: model.feed.first) }\n            if foot.waiting > 0 {")
open(p, "w").write(s)
