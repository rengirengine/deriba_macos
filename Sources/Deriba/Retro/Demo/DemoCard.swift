import Foundation

/// The card of the demonstration. It reports a DNS server that is not responding. The repair solves this
/// problem, and Undo restores it.
struct DemoCard {
    /// The end of the repair, or nil before the repair.
    var repaired: Date?
    /// The time of an earlier repair, which the card lists in `repaired_today`.
    var repairedEarlier = Date.now.addingTimeInterval(-4_000)
    /// True after the user has answered the question that follows the repair.
    var isAnswered = false

    static let repair = "change_name_server"
    private static let result = "Your Mac can reach websites again. Deriba will restore your previous DNS server as soon as it responds."

    /// The cards that `deriba fix --json` prints, with the delay in seconds before each one.
    func cardsOfRepair(endedAt now: Date) -> [(seconds: Double, card: [String: Any])] {
        [(0.3, working), (3.5, Self(repaired: now).card)]
    }

    var card: [String: Any] {
        guard repaired != nil else {
            return document([
                "action": ["label": "Change the DNS server", "needs_helper": false, "repair": Self.repair],
                "headline": "Your Mac cannot reach websites because the DNS server is not responding.",
                "is_broken": true,
                "risk": "Until your DNS server responds again, Cloudflare or Quad9 receives the names of the websites that you open. Internal servers may be unreachable.",
                "state": "open",
                "why": ["The router 192.168.1.1 responds to pings.", "The DNS server 192.168.1.1 is not responding."],
            ])
        }
        return document([
            "headline": "The DNS server was not responding.",
            "question": isAnswered ? NSNull() : ["about": Self.repair, "text": "May Deriba change the DNS server automatically in the future?"],
            "result": Self.result,
            "state": "done",
            "undo": ["label": "Undo", "record_id": "20261227T080000-\(Self.repair)"],
        ])
    }

    /// The response to `deriba ask`: a report for the internet provider if the text contains "report",
    /// otherwise the explanation of a Wi-Fi problem.
    func answer(to text: String) -> [String: Any] {
        if text.lowercased().contains("report") {
            return document([
                "copy": ["label": "Copy the report", "text": "Report on outages and packet loss of an internet connection\n…"],
                "headline": "Deriba created the report about the last 7 days for your internet provider.",
            ])
        }
        return document([
            "headline": "Your Wi-Fi signal was weak between 14:55 and 15:10. Your internet provider did not have a problem.",
            "why": ["The router 192.168.1.1 lost 22% of the pings.", "The Wi-Fi signal was -82 dBm."],
        ])
    }

    private var working: [String: Any] {
        document(["headline": "Deriba is changing the DNS server.", "is_broken": true, "state": "working"])
    }

    private var repairedToday: [[String: Any]] {
        [["text": "Deriba restarted Wi-Fi. The connection returned after 14 seconds.", "unix_seconds": Int(repairedEarlier.timeIntervalSince1970)]]
    }

    /// A card without a problem, in which `changes` replaces some of the fields.
    private func document(_ changes: [String: Any]) -> [String: Any] {
        let quiet: [String: Any] = [
            "action": NSNull(), "advice": "", "copy": NSNull(), "headline": "Your internet connection is working.", "is_broken": false, "question": NSNull(),
            "repaired_today": repairedToday, "result": "", "risk": "", "state": "quiet", "tip": "", "tip_kind": "", "undo": NSNull(), "why": [] as [Any],
        ]
        return quiet.adding(changes)
    }
}
