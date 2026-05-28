// AsyncTitleFetcher.swift
// Fetches the <title> of a web page asynchronously.
//
// No dependencies. No HTML parser. Just URLSession + string range search.
// Handles encoding detection, common HTML entities, and timeouts.
// Designed to be fast and cheap — doesn't download the full page.
//
// Usage:
//   let title = await AsyncTitleFetcher.fetch(url)
//   let title = try await AsyncTitleFetcher.fetchThrowing(url)
//
// No libraries. No dependencies. Drop this file into your project and use it.

import Foundation

// MARK: - AsyncTitleFetcher

enum AsyncTitleFetcher {

    // MARK: - Configuration

    struct Config {
        /// Request timeout in seconds.
        var timeout: TimeInterval = 8

        /// Maximum bytes to download. Titles are always in the <head>,
        /// so 32 KB is more than enough for any real page.
        var maxBytes: Int = 32_768

        /// User-Agent sent with the request. Some servers block requests
        /// without a recognisable UA.
        var userAgent: String = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

        static let `default` = Config()
    }

    // MARK: - Errors

    enum FetchError: Error, LocalizedError {
        case invalidURL
        case httpError(Int)
        case noTitle
        case decodingFailed

        var errorDescription: String? {
            switch self {
            case .invalidURL:       return "Invalid URL"
            case .httpError(let c): return "HTTP \(c)"
            case .noTitle:          return "No <title> found"
            case .decodingFailed:   return "Could not decode response"
            }
        }
    }

    // MARK: - Public API

    /// Fetches the page title. Returns nil on any failure.
    /// Use this when you want fire-and-forget behaviour.
    static func fetch(_ url: URL, config: Config = .default) async -> String? {
        try? await fetchThrowing(url, config: config)
    }

    /// Fetches the page title. Throws a typed FetchError on failure.
    /// Use this when you want to handle specific failure cases.
    static func fetchThrowing(_ url: URL, config: Config = .default) async throws -> String {
        let data = try await download(url, config: config)
        let html = try decode(data, response: nil)
        return try extractTitle(from: html)
    }

    // MARK: - Batch

    /// Fetches titles for multiple URLs concurrently.
    /// Returns a dictionary mapping each URL to its title (nil if fetch failed).
    static func fetchAll(_ urls: [URL], config: Config = .default) async -> [URL: String?] {
        await withTaskGroup(of: (URL, String?).self) { group in
            for url in urls {
                group.addTask { (url, await fetch(url, config: config)) }
            }
            var results: [URL: String?] = [:]
            for await (url, title) in group { results[url] = title }
            return results
        }
    }

    // MARK: - Internals

    private static func download(_ url: URL, config: Config) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: config.timeout)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue(config.userAgent, forHTTPHeaderField: "User-Agent")
        // Ask for a range to avoid downloading large pages.
        // Most servers honour this; some ignore it — hence the maxBytes fallback below.
        request.setValue("bytes=0-\(config.maxBytes)", forHTTPHeaderField: "Range")

        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse,
           http.statusCode != 206,             // 206 = partial content (range request succeeded)
           !(200..<300).contains(http.statusCode) {
            throw FetchError.httpError(http.statusCode)
        }

        // Truncate in case the server ignored our Range header
        let truncated = data.count > config.maxBytes ? data.prefix(config.maxBytes) : data
        return (Data(truncated), response)
    }

    private static func decode(_ data: Data, response: URLResponse?) -> String? {
        // Try to detect the encoding from the HTTP Content-Type header
        if let http   = response as? HTTPURLResponse,
           let encName = http.textEncodingName,
           let cfEnc  = CFStringConvertIANACharSetNameToEncoding(encName as CFString) as CFStringEncoding?,
           cfEnc != kCFStringEncodingInvalidId {
            let nsEnc = CFStringConvertEncodingToNSStringEncoding(cfEnc)
            if let str = String(data: data, encoding: String.Encoding(rawValue: nsEnc)) {
                return str
            }
        }
        // Fallback: try UTF-8 then ISO-8859-1 (covers the vast majority of pages)
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
    }

    private static func decode(_ tuple: (Data, URLResponse)) throws -> String {
        guard let str = decode(tuple.0, response: tuple.1) else {
            throw FetchError.decodingFailed
        }
        return str
    }

    private static func extractTitle(from html: String) throws -> String {
        // Find <title ...> ... </title> using plain string range search.
        // An HTML parser would be more robust, but for extracting a single
        // top-of-document tag, this is fast and reliable enough.
        guard
            let openStart = html.range(of: "<title", options: .caseInsensitive),
            let openEnd   = html.range(of: ">", range: openStart.upperBound..<html.endIndex),
            let closeTag  = html.range(of: "</title>", options: .caseInsensitive,
                                       range: openEnd.upperBound..<html.endIndex)
        else {
            throw FetchError.noTitle
        }

        let raw = String(html[openEnd.upperBound..<closeTag.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let decoded = decodeHTMLEntities(raw)
        guard !decoded.isEmpty else { throw FetchError.noTitle }
        return decoded
    }

    /// Decodes the most common HTML entities.
    /// For a full implementation use an HTML parser — this covers ~99% of real titles.
    private static func decodeHTMLEntities(_ string: String) -> String {
        var result = string
        let entities: [(String, String)] = [
            ("&amp;",   "&"),
            ("&lt;",    "<"),
            ("&gt;",    ">"),
            ("&quot;",  "\""),
            ("&#39;",   "'"),
            ("&apos;",  "'"),
            ("&nbsp;",  " "),
            ("&ndash;", "–"),
            ("&mdash;", "—"),
            ("&laquo;", "«"),
            ("&raquo;", "»"),
            ("&copy;",  "©"),
            ("&reg;",   "®"),
            ("&trade;", "™"),
        ]
        for (entity, char) in entities {
            result = result.replacingOccurrences(of: entity, with: char)
        }
        // Numeric entities: &#60; or &#x3C;
        result = decodeNumericEntities(result)
        return result
    }

    private static func decodeNumericEntities(_ string: String) -> String {
        var result = string
        // Decimal: &#60;
        while let start = result.range(of: "&#"),
              let end   = result.range(of: ";", range: start.upperBound..<result.endIndex) {
            let numStr = String(result[start.upperBound..<end.lowerBound])
            if let codePoint = UInt32(numStr), let scalar = Unicode.Scalar(codePoint) {
                result.replaceSubrange(start.lowerBound...end.upperBound,
                                       with: String(scalar))
            } else { break }
        }
        // Hex: &#x3C;
        while let start = result.range(of: "&#x", options: .caseInsensitive),
              let end   = result.range(of: ";", range: start.upperBound..<result.endIndex) {
            let hexStr = String(result[start.upperBound..<end.lowerBound])
            if let codePoint = UInt32(hexStr, radix: 16), let scalar = Unicode.Scalar(codePoint) {
                result.replaceSubrange(start.lowerBound...end.upperBound,
                                       with: String(scalar))
            } else { break }
        }
        return result
    }
}
