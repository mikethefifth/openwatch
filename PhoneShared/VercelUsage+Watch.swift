import Foundation

extension WatchUsage {
  /// Compact copy of a Token Pass snapshot for the Watch complication.
  init(_ usage: VercelUsage) {
    self.init(
      windowUsedUSD: usage.window?.usedUSD,
      windowLimitUSD: usage.window?.limitUSD,
      windowResetsAt: usage.window?.resetsAt,
      monthlyFraction: usage.passFraction,
      monthlyRemainingUSD: usage.passRemainingUSD,
      monthlyGrantUSD: usage.monthlyGrantUSD,
      monthlyResetsAt: usage.passResetsAt,
      hasPass: usage.hasPass,
      updatedAt: usage.fetchedAt
    )
  }
}
