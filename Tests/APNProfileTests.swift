import Foundation

@main
enum APNProfileTestRunner {
    private static var failures = 0
    private static var checks = 0

    private static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        checks += 1
        if !condition {
            failures += 1
            fputs("FAIL APNProfileTests.swift:\(line) — \(message)\n", stderr)
        }
    }

    private static func parsePlist(_ data: Data) -> [String: Any]? {
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    static func main() {
        // 1. CMHK default preset
        do {
            let profile = try CSAPNProfileBuilder.build(CSAPNProfileConfig(preset: .cmhk))
            check(profile.filename == "RoamBuddy-CMHK-cmhk.mobileconfig", "cmhk: filename")
            check(profile.xmlString.contains("com.apple.cellular"), "cmhk: xml contains com.apple.cellular")
            let root = parsePlist(profile.data)
            check(root != nil, "cmhk: valid XML plist round-trip")
            check((root?["PayloadType"] as? String) == "Configuration", "cmhk: root PayloadType")
            check((root?["PayloadVersion"] as? Int) == 1, "cmhk: root PayloadVersion == 1")
            check((root?["PayloadIdentifier"] as? String) == CSAPNProfileBuilder.rootPayloadIdentifier, "cmhk: fixed root PayloadIdentifier")
            check((root?["PayloadRemovalDisallowed"] as? Bool) == false, "cmhk: removable")

            let content = root?["PayloadContent"] as? [[String: Any]]
            check(content?.count == 1, "cmhk: single cellular payload")
            let cell = content?.first
            check((cell?["PayloadType"] as? String) == "com.apple.cellular", "cmhk: cellular PayloadType")
            check((cell?["PayloadIdentifier"] as? String) == CSAPNProfileBuilder.cellularPayloadIdentifier, "cmhk: fixed cellular PayloadIdentifier")

            let attach = cell?["AttachAPN"] as? [String: Any]
            check((attach?["Name"] as? String) == "cmhk", "cmhk: AttachAPN.Name == cmhk")
            check((attach?["AllowedProtocolMask"] as? Int) == 3, "cmhk: AttachAPN IPv4/IPv6 dual")
            check(attach?["Username"] == nil && attach?["Password"] == nil, "cmhk: blank credentials omitted")

            let apns = cell?["APNs"] as? [[String: Any]]
            check(apns?.count == 1, "cmhk: 1 APN item")
            check((apns?.first?["Name"] as? String) == "cmhk", "cmhk: APNs[0].Name == cmhk")
            check((apns?.first?["AllowedProtocolMask"] as? Int) == 3, "cmhk: AllowedProtocolMask == 3")
            check((apns?.first?["AllowedProtocolMaskInRoaming"] as? Int) == 3, "cmhk: AllowedProtocolMaskInRoaming == 3")
            check((apns?.first?["AllowedProtocolMaskInDomesticRoaming"] as? Int) == 3, "cmhk: AllowedProtocolMaskInDomesticRoaming == 3")
            check((apns?.first?["DefaultProtocolMask"] as? Int) == 3, "cmhk: DefaultProtocolMask == 3")
            check(apns?.first?["EnableXLAT464"] == nil, "cmhk: EnableXLAT464 omitted when false")
        } catch {
            check(false, "cmhk: unexpected error \(error)")
        }

        // 2. CTM Postpaid / Chill & CTM Prepaid presets
        do {
            let ctm = try CSAPNProfileBuilder.build(CSAPNProfileConfig(preset: .ctmPostpaid))
            check(ctm.filename == "RoamBuddy-CTM-ctm-mobile.mobileconfig", "ctm postpaid: filename")
            let root = parsePlist(ctm.data)
            let cell = (root?["PayloadContent"] as? [[String: Any]])?.first
            let apn = (cell?["APNs"] as? [[String: Any]])?.first
            check((apn?["Name"] as? String) == "ctm-mobile", "ctm postpaid: APN == ctm-mobile")
            check((root?["PayloadIdentifier"] as? String) == CSAPNProfileBuilder.rootPayloadIdentifier, "ctm postpaid: shares root ID for safe in-place replacement")

            let prepaid = try CSAPNProfileBuilder.build(CSAPNProfileConfig(preset: .ctmPrepaid, protocolMask: .ipv4, includeAttachAPN: false))
            check(prepaid.filename == "RoamBuddy-CTM-Prepaid-ctmprepaid.mobileconfig", "ctm prepaid: filename")
            let pRoot = parsePlist(prepaid.data)
            let pCell = (pRoot?["PayloadContent"] as? [[String: Any]])?.first
            let pApn = (pCell?["APNs"] as? [[String: Any]])?.first
            check((pApn?["Name"] as? String) == "ctmprepaid", "ctm prepaid: APN == ctmprepaid")
            check((pApn?["AllowedProtocolMask"] as? Int) == 1, "ctm prepaid: IPv4 only mask == 1")
            check(pCell?["AttachAPN"] == nil, "ctm prepaid: AttachAPN omitted when disabled")
        } catch {
            check(false, "ctm: unexpected error \(error)")
        }

        // 3. Custom APN with CHAP auth, credentials, IPv6 + XLAT464
        do {
            let cfg = CSAPNProfileConfig(
                preset: .custom,
                apnName: "  mobile.example.net  ",
                username: "guest",
                password: "secret",
                authType: .chap,
                protocolMask: .ipv6,
                includeAttachAPN: true,
                enableXLAT464: true
            )
            let custom = try CSAPNProfileBuilder.build(cfg)
            let root = parsePlist(custom.data)
            let cell = (root?["PayloadContent"] as? [[String: Any]])?.first
            let apn = (cell?["APNs"] as? [[String: Any]])?.first
            let attach = cell?["AttachAPN"] as? [String: Any]
            check((apn?["Name"] as? String) == "mobile.example.net", "custom: trimmed APN name")
            check((apn?["Username"] as? String) == "guest" && (apn?["Password"] as? String) == "secret", "custom: credentials included")
            check((apn?["AuthenticationType"] as? String) == "CHAP", "custom: CHAP auth")
            check((apn?["AllowedProtocolMask"] as? Int) == 2, "custom: IPv6 mask == 2")
            check((apn?["EnableXLAT464"] as? Bool) == true, "custom: XLAT464 enabled")
            check((attach?["Username"] as? String) == "guest" && (attach?["AuthenticationType"] as? String) == "CHAP", "custom: AttachAPN mirrors auth")
        } catch {
            check(false, "custom: unexpected error \(error)")
        }

        // 4. Invalid APN rejection & filename sanitization
        var rejectedEmpty = false
        do { _ = try CSAPNProfileBuilder.build(CSAPNProfileConfig(preset: .custom, apnName: "   ")) } catch { rejectedEmpty = true }
        check(rejectedEmpty, "invalid: rejects blank APN")

        var rejectedSpace = false
        do { _ = try CSAPNProfileBuilder.build(CSAPNProfileConfig(preset: .custom, apnName: "bad apn")) } catch { rejectedSpace = true }
        check(rejectedSpace, "invalid: rejects internal whitespace")

        check(CSAPNProfileBuilder.sanitizeFilenameComponent("../cmhk/test") == "cmhk_test", "sanitize: strips traversal and slashes")

        if failures > 0 {
            fputs("\n\(failures) of \(checks) APN checks failed\n", stderr)
            exit(1)
        }
        print("PASS: \(checks) APN profile checks")
    }
}
