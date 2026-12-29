import SwiftUI

/// The Overview page: the card with the current problem, the box for questions, the Path graph of the current
/// diagnosis, and the dashboard with the most important graphs of the time window.
struct OverviewPlace: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PlacePage {
            if let card = app.repairer.card {
                CardView(card: card)
                BoxView()
                if !card.repairedToday.isEmpty {
                    RepairedToday(lines: card.repairedToday)
                        .padding(.leading, CardView.widthOfSymbol)
                }
            } else if let problem = app.repairer.problem ?? app.repairer.problemOfCard, problem != app.monitor.diagnosisProblem {
                // If the deriba program is missing, both problems are equal and `summary` shows the text.
                ProblemLabel(problem)
            }
            // The card replaces the summary of the diagnosis. However, it does not explain why a diagnosis is
            // missing.
            if app.repairer.card == nil || app.monitor.diagnosisProblem != nil {
                summary
            }
            if let diagnosis = app.monitor.diagnosis {
                GraphSlot(PathGraph(diagnosis: diagnosis))
                Dashboard()
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        let monitor = app.monitor
        if let diagnosis = monitor.diagnosis {
            SummaryHeader(diagnosis) {
                AdviceView(diagnosis.advice)
                Text("Deriba used the measurements from \(Format.time(diagnosis.windowStart)) to \(Format.time(diagnosis.windowEnd)) for this diagnosis.")
                    .font(.callout)
            }
        } else if let problem = monitor.diagnosisProblem {
            // An example is a missing configuration. The setup sheet helps to find the cause, but its checks
            // require the deriba program.
            let advice = Advice([problem])
            let setup = app.source == .missing ? [] : [AdvisedAction.checkSetup]
            SummaryHeader(
                severity: monitor.severity,
                summary: advice.sentences.first ?? problem,
                sentences: Array(advice.sentences.dropFirst())
            ) {
                AdviceButtons(advice.actions.filter { action in action != .checkSetup } + setup)
            }
        } else {
            SummaryHeader(severity: monitor.severity, summary: monitor.summary) {}
        }
    }
}
