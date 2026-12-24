// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import UIKit
import UniformTypeIdentifiers

/// Yield in the list of apps something can be shared to: a link that's shared to it is opened in the app.
@objc(ShareController) final class ShareController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task {
            if let link = await shared(), var c = URLComponents(string: "yield://import") {
                c.queryItems = [URLQueryItem(name: "url", value: link)]
                if let u = c.url { open(u) }
            }
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    /// The link, or the words around one.
    private func shared() async -> String? {
        for item in extensionContext?.inputItems as? [NSExtensionItem] ?? [] {
            for p in item.attachments ?? [] {
                if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !u.isFileURL { return u.absoluteString }
                if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let s = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String { return s }
            }
            if let s = item.attributedContentText?.string, s.contains("http") { return s }
        }
        return nil
    }

    /// Only the app around it can be asked to open something: it's at the end of the line. (What's asked of it isn't offered to extensions, so
    /// it's looked up by its name.)
    private func open(_ u: URL) {
        typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
        let how = NSSelectorFromString("openURL:options:completionHandler:")
        var r: UIResponder? = self
        while let x = r {
            if x is UIApplication, let f = x.method(for: how) { return unsafeBitCast(f, to: Open.self)(x, how, u as NSURL, [:], nil) }
            r = x.next
        }
    }
}
