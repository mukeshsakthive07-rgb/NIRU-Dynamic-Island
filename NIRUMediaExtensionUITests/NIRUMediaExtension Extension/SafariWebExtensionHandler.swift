import SafariServices

class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        guard let item = context.inputItems.first as? NSExtensionItem,
              let message = item.userInfo?[SFExtensionMessageKey] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: message),
              let jsonString = String(data: data, encoding: .utf8) else {
            context.completeRequest(returningItems: nil, completionHandler: nil)
            return
        }

        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.niru.safariMediaUpdate"),
            object: jsonString,
            userInfo: nil,
            deliverImmediately: true
        )

        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["status": "ok"]]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
