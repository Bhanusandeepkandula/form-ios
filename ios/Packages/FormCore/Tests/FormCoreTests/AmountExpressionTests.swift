import Testing
@testable import FormCore

@Suite("Typed amounts")
struct AmountExpressionTests {
    @Test func sums() {
        #expect(AmountExpression.evaluate("150") == 150)
        #expect(AmountExpression.evaluate("1,5") == 1.5)
        #expect(AmountExpression.evaluate("120+35") == 155)
        #expect(AmountExpression.evaluate("2 x 45") == 90)
        #expect(AmountExpression.evaluate("300-20") == 280)
        #expect(AmountExpression.evaluate("10+2×5") == 20)
    }

    @Test func refusals() {
        #expect(AmountExpression.evaluate("") == nil)
        #expect(AmountExpression.evaluate("abc") == nil)
        #expect(AmountExpression.evaluate("5-10") == nil)
        #expect(AmountExpression.evaluate("2++3") == nil)
        #expect(AmountExpression.evaluate("12/3") == nil)
    }
}
