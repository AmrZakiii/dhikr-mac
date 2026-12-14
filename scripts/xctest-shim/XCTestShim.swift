// Minimal XCTest stand-in used ONLY by scripts/run-domain-tests.sh while full Xcode is unavailable.
// Real builds use Apple's XCTest. Supports XCTestCase subclasses with `func testXxx() throws` methods.
import Foundation
import ObjectiveC

nonisolated(unsafe) var _shimFailures: [String] = []
nonisolated(unsafe) var _shimCurrent = ""

@objcMembers open class XCTestCase: NSObject {
    public required override init() { super.init() }
    open func setUp() {}
    open func tearDown() {}
    open func setUpWithError() throws {}
}

public func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    _shimFailures.append("\(_shimCurrent): \(URL(fileURLWithPath: "\(file)").lastPathComponent):\(line) \(message)")
}
public func XCTAssertTrue(_ e: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { if try !e() { XCTFail("XCTAssertTrue failed \(m())", file: file, line: line) } } catch { XCTFail("threw \(error) \(m())", file: file, line: line) }
}
public func XCTAssert(_ e: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(try e(), m(), file: file, line: line)
}
public func XCTAssertFalse(_ e: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { if try e() { XCTFail("XCTAssertFalse failed \(m())", file: file, line: line) } } catch { XCTFail("threw \(error) \(m())", file: file, line: line) }
}
public func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if x != y { XCTFail("XCTAssertEqual failed: (\(x)) != (\(y)) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error) \(m())", file: file, line: line) }
}
public func XCTAssertEqual<T: FloatingPoint>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, accuracy: T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if abs(x - y) > accuracy { XCTFail("XCTAssertEqual failed: (\(x)) != (\(y)) ±\(accuracy) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertNotEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if x == y { XCTFail("XCTAssertNotEqual failed: (\(x)) == (\(y)) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertNil(_ e: @autoclosure () throws -> Any?, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { if let v = try e() { XCTFail("XCTAssertNil failed: \(v) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertNotNil(_ e: @autoclosure () throws -> Any?, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { if try e() == nil { XCTFail("XCTAssertNotNil failed \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertGreaterThan<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if !(x > y) { XCTFail("XCTAssertGreaterThan failed: \(x) <= \(y) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if !(x >= y) { XCTFail("XCTAssertGreaterThanOrEqual failed: \(x) < \(y) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertLessThan<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if !(x < y) { XCTFail("XCTAssertLessThan failed: \(x) >= \(y) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertLessThanOrEqual<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { let x = try a(), y = try b(); if !(x <= y) { XCTFail("XCTAssertLessThanOrEqual failed: \(x) > \(y) \(m())", file: file, line: line) } } catch { XCTFail("threw \(error)", file: file, line: line) }
}
public func XCTAssertThrowsError<T>(_ e: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line, _ handler: (Error) -> Void = { _ in }) {
    do { _ = try e(); XCTFail("XCTAssertThrowsError: did not throw \(m())", file: file, line: line) } catch { handler(error) }
}
public func XCTAssertNoThrow<T>(_ e: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    do { _ = try e() } catch { XCTFail("XCTAssertNoThrow: threw \(error) \(m())", file: file, line: line) }
}
public func XCTUnwrap<T>(_ e: @autoclosure () throws -> T?, _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) throws -> T {
    guard let v = try e() else { XCTFail("XCTUnwrap failed \(m())", file: file, line: line); throw NSError(domain: "XCTUnwrap", code: 1) }
    return v
}

@main struct ShimRunner {
    static func main() {
        var count: UInt32 = 0
        guard let image = class_getImageName(XCTestCase.self),
              let names = objc_copyClassNamesForImage(image, &count) else { return }
        var ran = 0
        var all: [(String, AnyClass)] = []
        for i in 0..<Int(count) {
            let name = String(cString: names[i])
            guard let c = NSClassFromString(name), class_getSuperclass(c) == XCTestCase.self else { continue }
            all.append((name, c))
        }
        for (name, c) in all.sorted(by: { $0.0 < $1.0 }) {
            var mcount: UInt32 = 0
            guard let methods = class_copyMethodList(c, &mcount) else { continue }
            var sels: [Selector] = []
            for j in 0..<Int(mcount) {
                let sel = method_getName(methods[j])
                let s = NSStringFromSelector(sel)
                if s.hasPrefix("test") && !s.contains(":") { sels.append(sel) }
                if s.hasPrefix("test") && s.hasSuffix("AndReturnError:") { sels.append(sel) }
            }
            free(methods)
            for sel in sels.sorted(by: { NSStringFromSelector($0) < NSStringFromSelector($1) }) {
                let obj = (c as! XCTestCase.Type).init()
                _shimCurrent = "\(name).\(NSStringFromSelector(sel))"
                obj.setUp(); try? obj.setUpWithError()
                let before = _shimFailures.count
                if NSStringFromSelector(sel).hasSuffix("AndReturnError:") {
                    var err: NSError? = nil
                    typealias F = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
                    let imp = unsafeBitCast(obj.method(for: sel), to: F.self)
                    if !imp(obj, sel, &err) { XCTFail("threw \(String(describing: err))") }
                } else {
                    _ = obj.perform(sel)
                }
                obj.tearDown()
                ran += 1
                print(_shimFailures.count == before ? "PASS" : "FAIL", _shimCurrent)
            }
        }
        print("\nRan \(ran) tests, \(_shimFailures.count) failures")
        for f in _shimFailures { print("  ✗", f) }
        exit(_shimFailures.isEmpty && ran > 0 ? 0 : 1)
    }
}
