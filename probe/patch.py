def sub(p,pairs):
    s=open(p).read()
    for a,b in pairs:
        assert s.count(a)==1,(p,s.count(a),a); s=s.replace(a,b)
    open(p,'w').write(s)
sub('Poopalz/Features/Play/PlayArea.swift',[
 ('Color.clear.contentShape(.rect).onTapGesture { pick(nil) }.accessibilityHidden(true)','Color.clear.contentShape(.rect).onTapGesture(coordinateSpace: .global) { at in NSLog("RINGLOG outside tapped at %@", "\\(at)"); pick(nil) }.accessibilityHidden(true)'),
 ('{ pick($0) } onClose: { pick(nil) }','{ NSLog("RINGLOG picked"); pick($0) } onClose: { NSLog("RINGLOG escape"); pick(nil) }'),
 ('{ isPicking.toggle() }','{ NSLog("RINGLOG react button"); isPicking.toggle() }'),
 ('.modifier(PlayHues())\n','.modifier(PlayHues())\n        .onAppear { NSLog("RINGLOG loo appears") }.onDisappear { NSLog("RINGLOG loo goes") }\n        .onChange(of: isPicking) { NSLog("RINGLOG picking %@", "\\(isPicking)") }\n'),
])
sub('Poopalz/Features/Feed/ReactionWheel.swift',[
 ('else { typing.toggle() }','else { NSLog("RINGLOG plus"); typing.toggle() }'),
 ('if window != nil { becomeFirstResponder() }','NSLog("RINGLOG field window %@", "\\(window != nil)"); if window != nil { NSLog("RINGLOG field first %@", "\\(becomeFirstResponder())") }'),
 ('        .onAppear { withAnimation(.spring(response: 0.4','        .onAppear { NSLog("RINGLOG ring appears") }.onDisappear { NSLog("RINGLOG ring goes") }\n        .onAppear { withAnimation(.spring(response: 0.4'),
])
import re
p='PoopalzUITests/FirstDropUITests.swift'; s=open(p).read()
a='            any.tap()\n            XCTAssertTrue(app.textViews["react.keyboard"].waitForExistence(timeout: patience))'
assert s.count(a)==1
s=s.replace(a,'            NSLog("RINGLOG test taps + at %@", "\\(any.frame)")\n            any.tap()\n            XCTAssertTrue(app.textViews["react.keyboard"].waitForExistence(timeout: 25))')
open(p,'w').write(s)
