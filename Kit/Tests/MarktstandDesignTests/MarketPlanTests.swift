import CoreGraphics
import MarktstandCore
import Testing
@testable import MarktstandDesign

struct MarketPlanTests {
    private let full: [(department: Department, count: Int)] = [
        (.produce, 5), (.bakery, 2), (.meat, 2), (.chilled, 5), (.pantry, 6), (.drinks, 2), (.drugstore, 2), (.household, 1),
    ]
    private let few: [(department: Department, count: Int)] = [(.produce, 2), (.bakery, 1), (.chilled, 2), (.drugstore, 1)]

    @Test(arguments: [CGSize(width: 1376, height: 900), CGSize(width: 1000, height: 900), CGSize(width: 834, height: 1100), CGSize(width: 420, height: 700)])
    func keepsStoreOrderAndFillsEveryRow(size: CGSize) {
        for counts in [full, few] {
            let plan = MarketPlan(counts, in: size)
            #expect(plan.rows.flatMap(\.self).map(\.department) == counts.map(\.department))
            #expect(plan.rows.allSatisfy { $0.reduce(0) { $0 + $1.columns } == plan.columns })
        }
    }

    @Test func fewItemsAreShownLarger() throws {
        let size = CGSize(width: 1376, height: 900)
        let large = try #require(MarketPlan(few, in: size).imageHeight)
        #expect(large > (MarketPlan(full, in: size).imageHeight ?? 0))
    }

    @Test func manyItemsBecomeDense() {
        let many = Department.allCases.map { (department: $0, count: 12) }
        #expect(MarketPlan(many, in: CGSize(width: 1000, height: 800)).imageHeight == nil)
    }

    @Test func accessibilitySizesUseOneDepartmentPerRow() {
        let plan = MarketPlan(full, in: CGSize(width: 1376, height: 900), textScale: 2.5, isAccessibilitySize: true)
        #expect(plan.rows.allSatisfy { $0.count == 1 })
    }

    @Test func survivesEmptyInput() {
        #expect(MarketPlan([], in: CGSize(width: 1000, height: 800)).rows.isEmpty)
        #expect(MarketPlan(full, in: .zero).rows.isEmpty)
    }
}
