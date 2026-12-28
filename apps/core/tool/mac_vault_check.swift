// Build on the disposable Mac runner only. Never query Core's own account.
import Foundation
import Security

let args = CommandLine.arguments
guard args.count == 3, let account = UUID(uuidString: args[2]) else { exit(2) }
let sample = Data("readback-fixture".utf8)
var query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrAccount as String: account.uuidString,
    kSecAttrService as String: "dev.khonager.core.test.vault",
    kSecAttrSynchronizable as String: false,
]
func check(_ status: OSStatus) {
    guard status == errSecSuccess else {
        print("Keychain test returned OSStatus \(status)")
        exit(1)
    }
}
switch args[1] {
case "write":
    query[kSecValueData as String] = sample
    query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    check(SecItemAdd(query as CFDictionary, nil))
case "reopen":
    var lookup = query
    lookup[kSecReturnData as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    var value: CFTypeRef?
    check(SecItemCopyMatching(lookup as CFDictionary, &value))
    check(SecItemDelete(query as CFDictionary))
    guard (value as? Data) == sample else { exit(1) }
    print("Sandboxed test item verified on a second launch and removed.")
default:
    exit(2)
}
