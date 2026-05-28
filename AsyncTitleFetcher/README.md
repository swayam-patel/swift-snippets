# AsyncTitleFetcher

Fetches the `<title>` of a web page asynchronously. No dependencies, no HTML parser — just URLSession and string parsing.

---

## Drop-in usage

Copy `AsyncTitleFetcher.swift` into your project.

```swift
// Returns nil on failure — simple and safe
let title = await AsyncTitleFetcher.fetch(url)

// Throws a typed error if you want to handle failures
do {
    let title = try await AsyncTitleFetcher.fetchThrowing(url)
    print(title)
} catch AsyncTitleFetcher.FetchError.noTitle {
    print("Page has no <title>")
} catch AsyncTitleFetcher.FetchError.httpError(let code) {
    print("HTTP \(code)")
}

// Fetch multiple URLs concurrently
let titles = await AsyncTitleFetcher.fetchAll([url1, url2, url3])
// titles: [URL: String?]
```

---

## Configuration

```swift
var config = AsyncTitleFetcher.Config()
config.timeout   = 5          // seconds (default: 8)
config.maxBytes  = 16_384     // bytes to download (default: 32 KB)
config.userAgent = "MyApp/1.0"

let title = await AsyncTitleFetcher.fetch(url, config: config)
```

---

## How it works

**Partial download** — sends a `Range: bytes=0-32768` header so servers only return the first 32 KB. The `<title>` tag is always in the `<head>`, which is always near the top of the document. Most pages return under 32 KB of HTML before the title anyway.

**Encoding detection** — reads the `Content-Type` response header for a charset, falls back to UTF-8, then ISO-8859-1. Handles the vast majority of pages correctly.

**No HTML parser** — uses `String.range(of:)` to find `<title>` and `</title>`. Faster and simpler than pulling in a parser for a single tag extraction. Handles malformed HTML gracefully (returns `FetchError.noTitle`).

**HTML entities** — decodes named entities (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&nbsp;`, `&ndash;`, `&mdash;`, and more) plus numeric entities (`&#60;`, `&#x3C;`).

---

## Error types

```swift
AsyncTitleFetcher.FetchError.invalidURL      // URL couldn't be formed
AsyncTitleFetcher.FetchError.httpError(Int)  // non-2xx response
AsyncTitleFetcher.FetchError.noTitle         // no <title> tag found
AsyncTitleFetcher.FetchError.decodingFailed  // couldn't decode the HTML
```

---

## Requirements

- macOS 12+ / iOS 15+
- `NSAppTransportSecurity` configured in Info.plist if you need HTTP (non-HTTPS) URLs
- No special entitlements — uses standard `URLSession`
