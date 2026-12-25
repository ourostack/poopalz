import re,sys
p='PoopalzUITests/FirstDropUITests.swift'; s=open(p).read()
line='        XCTFail("no \\"\\(label)\\" that can be tapped (\\(copies.count) in the tree)", file: file, line: line)'
assert s.count(line)==1
new='''        let seen = copies.allElementsBoundByIndex.map { "\\($0.frame) hittable=\\($0.isHittable)" }.joined(separator: " | ")
        let tree = XCTAttachment(string: XCUIApplication().debugDescription)
        tree.name = "tree"; tree.lifetime = .keepAlways; add(tree)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "stuck"; shot.lifetime = .keepAlways; add(shot)
        XCTFail("COPIES \\(label) \\(copies.count): \\(seen)", file: file, line: line)'''
open(p,'w').write(s.replace(line,new))
