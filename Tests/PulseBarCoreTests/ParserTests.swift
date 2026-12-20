import Foundation
import Testing
@testable import PulseBarCore

@Test func sshConfigParsesNamedHostsAndSkipsWildcards() {
    let text = """
    Host *
      User ignored

    Host build
      HostName build.example.com
      User deploy
      Port 2222
      IdentityFile ~/.ssh/build

    Host *.internal
      User nope

    Host nas
      HostName 10.0.0.8
    """
    let hosts = SSHConfig.parse(text)
    #expect(hosts.map(\.alias) == ["build", "nas"])
    #expect(hosts[0].hostname == "build.example.com")
    #expect(hosts[0].user == "deploy")
    #expect(hosts[0].port == 2222)
    #expect(hosts[1].hostname == "10.0.0.8")
}

@Test func sshSampleParserReadsRemoteMetrics() {
    let host = SSHHost(alias: "build", hostname: "build.example.com", user: "deploy")
    let output = """
    HOST builder
    CPU 12.5
    MEM 1000 4000
    LOAD 0.10 0.20 0.30
    NET 800 400 0.4
    DISK / 50 100
    DISK /data 20 80
    """
    let snapshot = SSHSampler.parse(output: output, host: host)
    #expect(snapshot.reachable)
    #expect(snapshot.remoteHostname == "builder")
    #expect(snapshot.cpuPercent == 12.5)
    #expect(snapshot.memoryUsedBytes == 1000)
    #expect(snapshot.downloadBytesPerSecond == 2000)
    #expect(snapshot.disks.count == 2)
    #expect(snapshot.disks[0].mount == "/")
}

@Test func codexReaderUsesAccountLimitAndSkipsNamedSublimit() {
    let account = """
    {"timestamp":"2026-12-20T04:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","limit_name":null,"primary":{"used_percent":40,"window_minutes":300,"resets_at":1893456000},"secondary":{"used_percent":10,"window_minutes":10080,"resets_at":1893456000},"plan_type":"plus"}}}
    """
    let sublimit = """
    {"timestamp":"2026-12-20T05:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex_bengalfox","limit_name":"GPT-5.3-Codex-Spark","primary":{"used_percent":90,"window_minutes":300,"resets_at":1893456000},"secondary":{"used_percent":90,"window_minutes":10080,"resets_at":1893456000}}}}
    """
    let parsed = CodexUsageReader.parseLine(account)
    #expect(parsed?.primary?.usedPercent == 40)
    #expect(parsed?.plan == "plus")
    #expect(CodexUsageReader.parseLine(sublimit) == nil)
}

@Test func antigravityParserReadsQuotaGroups() {
    let json = """
    {
      "status": "SUCCESS",
      "command": {
        "data": {
          "groups": [
            {
              "name": "Gemini Models",
              "buckets": [
                {"id": "gemini-weekly", "name": "Weekly Limit Remaining", "window": "weekly", "remaining_fraction": 0.44, "reset_time": "2026-12-28T07:58:22Z"},
                {"id": "gemini-5h", "name": "Five Hour Limit Remaining", "window": "5h", "remaining_fraction": 1, "reset_time": "2026-12-20T08:00:00Z"}
              ]
            },
            {
              "name": "Claude and GPT models",
              "buckets": [
                {"id": "3p-5h", "name": "Five Hour Limit Remaining", "window": "5h", "disabled": true, "remaining_fraction": 1}
              ]
            }
          ]
        }
      }
    }
    """
    let usage = AntigravityUsageReader.parse(jsonText: json, now: Date(timeIntervalSince1970: 1_798_000_000))
    #expect(usage.status == .ready)
    #expect(usage.windows.count == 3)
    #expect(usage.windows[0].remainingPercent == 44)
    #expect(usage.windows[2].disabled)
    #expect(usage.headline.contains("44%"))
}

@Test func codexAppServerReadsAccountLimitsAndSkipsNamedBucket() {
    let result: [String: Any] = [
        "rateLimits": [
            "limitId": "codex",
            "limitName": NSNull(),
            "primary": ["usedPercent": 40, "windowDurationMins": 300, "resetsAt": 1_893_456_000],
            "secondary": ["usedPercent": 10, "windowDurationMins": 10_080, "resetsAt": 1_893_456_000],
            "planType": "plus",
        ],
        "rateLimitsByLimitId": [
            "codex": [
                "limitId": "codex",
                "limitName": NSNull(),
                "primary": ["usedPercent": 40, "windowDurationMins": 300, "resetsAt": 1_893_456_000],
                "secondary": ["usedPercent": 10, "windowDurationMins": 10_080, "resetsAt": 1_893_456_000],
                "planType": "plus",
            ],
            "codex_spark": [
                "limitId": "codex_spark",
                "limitName": "Spark",
                "primary": ["usedPercent": 90, "windowDurationMins": 300, "resetsAt": 1_893_456_000],
            ],
        ],
    ]
    let usage = CodexAppServer.parse(result: result, now: Date(timeIntervalSince1970: 1_800_000_000))
    #expect(usage?.status == .ready)
    #expect(usage?.windows.count == 2)
    #expect(usage?.windows.first?.remainingPercent == 60)
    #expect(usage?.lines.contains("Plan: plus") == true)
}

@Test func antigravitySignInAndAPIKeyMessagesNeedSetup() {
    let signedOut = AntigravityUsageReader.parse(
        jsonText: #"{"status":"ERROR","error":"Please sign in to view account usage."}"#,
        now: Date()
    )
    #expect(signedOut.status == .missingSetup)

    let apiKey = AntigravityUsageReader.antigravitySetupMessage(
        "/usage failed: not available with a Gemini API key; see https://aistudio.google.com/usage"
    )
    #expect(apiKey?.status == .missingSetup)
}

@Test func grokSignedOutTextIsDetectedAndNullPeriodStillParses() {
    #expect(GrokCLIUsageReader.isSignedOut("Error: Not signed in. Run grok login."))
    let usage = GrokCLIUsageReader.parse(
        jsonText: #"{"status":"ok","plan":"Free","period":null,"usedPercent":0,"resetsAt":"2026-12-28T00:55:02Z"}"#,
        now: Date(timeIntervalSince1970: 1_798_000_000)
    )
    #expect(usage.status == .ready)
    #expect(usage.windows.first?.remainingPercent == 100)
    #expect(usage.headline.contains("plan"))
}

@Test func grokPlanParserReadsUsedPercent() {
    let json = """
    {"status":"ok","plan":"Super","period":"weekly","usedPercent":68.31,"resetsAt":"2026-12-28T01:56:22Z","payAsYouGo":{"mode":"unlimited","usedCents":0}}
    """
    let usage = GrokCLIUsageReader.parse(jsonText: json, now: Date(timeIntervalSince1970: 1_798_000_000))
    #expect(usage.status == .ready)
    #expect(abs((usage.windows.first?.remainingPercent ?? 0) - 31.69) < 0.001)
    #expect(usage.lines.contains("Plan: Super"))
}

@Test func deepSeekBalancePrefersUSD() throws {
    let data = Data("""
    {"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"10.00","granted_balance":"0.00","topped_up_balance":"10.00"},{"currency":"USD","total_balance":"4.50","granted_balance":"1.00","topped_up_balance":"3.50"}]}
    """.utf8)
    let parsed = try DeepSeekUsageClient.parseBalance(data)
    #expect(parsed.currency == "USD")
    #expect(parsed.total == 4.5)
    #expect(parsed.available)
}

@Test func grokPrepaidBalanceUsesCentMagnitude() throws {
    let data = Data(#"{"total":{"val":"-1250"},"changes":[]}"#.utf8)
    let dollars = try GrokAPIUsageClient.parsePrepaidBalance(data)
    #expect(dollars == 12.5)
}

@Test func systemSamplerReturnsPlausibleLocalMetrics() {
    let sampler = SystemSampler()
    _ = sampler.sample()
    Thread.sleep(forTimeInterval: 0.3)
    let snapshot = sampler.sample()
    #expect(snapshot.cpu.usagePercent >= 0)
    #expect(snapshot.cpu.usagePercent <= 100)
    #expect(snapshot.memory.totalBytes > 0)
    #expect(snapshot.memory.usedBytes <= snapshot.memory.totalBytes)
    #expect(!snapshot.disks.isEmpty)
}
