import Testing
import Foundation
@testable import HeadroomCore

private func codexFixture() throws -> Data {
    let url = Bundle.module.url(forResource: "Fixtures/codex_usage", withExtension: "json")
    return try Data(contentsOf: #require(url))
}

@Test func parsesBothCodexWindows() throws {
    let result = try CodexUsage.parse(codexFixture(), fetchedAt: Date())
    #expect(result.usage.session?.percent == 100)
    #expect(result.usage.weekly?.percent == 16)
    #expect(result.usage.scoped.isEmpty)
}

@Test func convertsTheEpochToADate() throws {
    let result = try CodexUsage.parse(codexFixture(), fetchedAt: Date())
    #expect(result.usage.session?.resetsAt == Date(timeIntervalSince1970: 1_788_548_409))
}

@Test func extractsTheEmailAndPlan() throws {
    let result = try CodexUsage.parse(codexFixture(), fetchedAt: Date())
    #expect(result.email == "account@example.com")
    #expect(result.plan == "team")
}

/// See `anEmptyResponseGivesNoWindowsAtAll` — an absent window is absent, not
/// a window sitting at zero.
@Test func aMissingRateLimitSectionGivesNoWindowsAtAll() throws {
    let result = try CodexUsage.parse(Data(#"{"email":"a@b.pl"}"#.utf8), fetchedAt: Date())
    #expect(result.usage.session == nil)
    #expect(result.usage.weekly == nil)
    #expect(result.usage.windows.isEmpty)
    #expect(result.usage.knownPercent == nil)
}

@Test func usageBasedBusinessPlanWithoutRateLimitReportsStatusNote() throws {
    let json = #"{"plan_type":"self_serve_business_usage_based","rate_limit":null,"credits":{"has_credits":true,"overage_limit_reached":false},"spend_control":{"reached":false,"individual_limit":null}}"#
    let result = try CodexUsage.parse(Data(json.utf8), fetchedAt: Date())
    #expect(result.usage.windows.isEmpty)
    #expect(result.usage.statusNote == "Usage-based plan — no fixed rate limits.")
}

@Test func usageBasedBusinessPlanWithIndividualLimitReportsSpendPercent() throws {
    let json = #"{"plan_type":"self_serve_business_usage_based","rate_limit":null,"spend_control":{"reached":false,"individual_limit":{"used":40,"limit":100,"reset_at":1798761600}}}"#
    let result = try CodexUsage.parse(Data(json.utf8), fetchedAt: Date())
    #expect(result.usage.session?.label == "Spend cap")
    #expect(result.usage.session?.percent == 40)
}

@Test func usageBasedBusinessPlanAtSpendCapReportsFull() throws {
    let json = #"{"plan_type":"self_serve_business_usage_based","rate_limit":null,"credits":{"has_credits":true,"overage_limit_reached":true},"spend_control":{"reached":false}}"#
    let result = try CodexUsage.parse(Data(json.utf8), fetchedAt: Date())
    #expect(result.usage.session?.label == "Spend cap")
    #expect(result.usage.session?.percent == 100)
}
