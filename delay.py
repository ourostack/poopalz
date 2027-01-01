p = "Poopalz/Features/Wheel/WheelScreen.swift"
s = open(p).read(); a = "withAnimation(.smooth, completionCriteria"
assert s.count(a) == 1
open(p, "w").write(s.replace(a, "withAnimation(.smooth.delay(0.12), completionCriteria"))
