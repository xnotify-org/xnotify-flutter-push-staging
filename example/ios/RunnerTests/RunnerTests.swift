import Testing
import XNotifyEventTracker

struct RunnerTests {
  @Test func reportsItsBuild() {
    #expect(!EventTracker.buildInfo.isEmpty)
  }
}
