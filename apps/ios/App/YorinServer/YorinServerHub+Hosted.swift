import Foundation
import SourceRuntime

extension YorinServerHub {
    /// A connected server (not this iPhone's own engine) that runs Mihon, with the address of its `mihon/call`.
    func mihonHost() -> (name: String, url: URL)? {
        for record in servers where !record.isOnThisIPhone && record.parsedState == .connected
            && record.engines.contains(YorinServerRules.mihon) {
            if let urls = urls(record), let url = URL(string: urls.mihonCall) {
                return (record.name, url)
            }
        }
        return nil
    }
}
