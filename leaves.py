p = "Poopalz/Features/Wheel/WheelScreen.swift"
s = open(p).read(); a = "        held.wrappedValue = foot\n"
assert s.count(a) == 1
open(p, "w").write(s.replace(a, ""))
