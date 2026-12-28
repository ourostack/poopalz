import XCTest

extension XCTestCase {
    /// One pixel column at `x`, between two heights in points, is one colour.
    func assertOneColour(_ app: XCUIApplication, x: CGFloat, from top: CGFloat, to bottom: CGFloat, named name: String,
                         file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        guard let image = app.screenshot().image.cgImage, window.width > 0 else { return XCTFail("\(name): no picture", file: file, line: line) }
        let scale = CGFloat(image.width) / window.width
        var pixels = [UInt8](repeating: 0, count: image.height * 4)
        guard let cut = image.cropping(to: CGRect(x: (x * scale).rounded(), y: 0, width: 1, height: CGFloat(image.height))),
              let context = CGContext(data: &pixels, width: 1, height: image.height, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return XCTFail("\(name): the picture could not be read", file: file, line: line) }
        context.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: image.height))
        let first = max(0, Int(top * scale)), last = min(image.height, Int(bottom * scale))
        guard first < last else { return XCTFail("\(name): nothing to look at", file: file, line: line) }
        func colour(_ row: Int) -> [Int] { (0..<3).map { Int(pixels[row * 4 + $0]) } }
        let middle = colour((first + last) / 2)
        let odd = (first..<last).filter { row in zip(colour(row), middle).contains { abs($0 - $1) > 12 } }
        XCTAssertTrue(odd.isEmpty, "\(name) (\(odd.count) of \(last - first) pixels at x \(Int(x)) differ, from "
            + "\(Int(CGFloat(odd.first ?? 0) / scale)) to \(Int(CGFloat(odd.last ?? 0) / scale)) pt)", file: file, line: line)
    }
}
