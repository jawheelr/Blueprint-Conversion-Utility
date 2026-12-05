import Foundation

/// Links into the Jamf Pro web interface, which is a different address from the Platform API URL.
enum JamfProLinks {
    /// A problem with a Jamf Pro address the administrator typed, or nil when it is usable.
    static func validationProblem(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Enter your Jamf Pro address, for example https://yourorg.jamfcloud.com." }
        guard let url = try? Validators.platformBaseURL(trimmed), let host = url.host?.lowercased() else {
            return "Enter a full https address with a host name, for example https://yourorg.jamfcloud.com."
        }
        if host.hasPrefix("api.") || host.contains(".api.") {
            return "That looks like the Platform API address. Enter the address you use to sign in to Jamf Pro, for example https://yourorg.jamfcloud.com."
        }
        return nil
    }

    /// The Jamf Pro page for one Classic configuration profile.
    static func profileURL(base raw: String, id: String, mobile: Bool) -> URL? {
        guard validationProblem(raw) == nil,
              let base = try? Validators.platformBaseURL(raw),
              !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + "/" + (mobile ? "iOSConfigurationProfiles.html" : "OSXConfigurationProfiles.html")
        components.queryItems = [URLQueryItem(name: "id", value: id), URLQueryItem(name: "o", value: "r")]
        return components.url
    }
}

/// Turns an HTML error page into the short text a person needs to read.
enum HTMLText {
    static func plain(_ html: String) -> String {
        guard html.contains("<") else { return html.trimmingCharacters(in: .whitespacesAndNewlines) }
        var text = html
        let removals = [#"(?is)<head\b.*?</head\b[^>]*>"#, #"(?is)<script\b.*?</script\b[^>]*>"#, #"(?is)<style\b.*?</style\b[^>]*>"#]
        for pattern in removals {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: #"(?i)</p>|<br\s*/?>|</div>|</h\d>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, value) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        let lines = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: " - ")
    }
}
