import SwiftUI

/// The form fields for the method of a measurement and its settings. The sheet for a new target and the Ping
/// window share them.
struct MethodFields: View {
    @Binding var target: PlannedTarget
    /// The label of the option that also measures all routers on the way.
    var routeTitle = "Record Route"

    var body: some View {
        Picker("Measure With", selection: $target.method) {
            ForEach(PlannedTarget.Method.allCases) { method in
                Text(method.title).tag(method)
            }
        }
        switch target.method {
        case .ping:
            Toggle(routeTitle, isOn: $target.recordsRoute)
            Toggle("Use IPv6", isOn: $target.usesIPv6)
        case .webPage:
            EmptyView()
        case .tcpConnection:
            TextField("Port", value: $target.port, format: .number.grouping(.never))
        case .dnsQuery:
            TextField("Host Name to Look Up", text: $target.lookup, prompt: Text("example.com"))
        }
    }
}
