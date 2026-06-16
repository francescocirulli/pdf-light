import CoreServices
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: set-default-pdf <bundle-id>\n", stderr)
    exit(2)
}

let bundleID = CommandLine.arguments[1] as CFString
let pdfType = "com.adobe.pdf" as CFString
let role = LSRolesMask.all

let status = LSSetDefaultRoleHandlerForContentType(pdfType, role, bundleID)
guard status == noErr else {
    fputs("Failed to set default PDF handler. OSStatus: \(status)\n", stderr)
    exit(1)
}

if let currentHandler = LSCopyDefaultRoleHandlerForContentType(pdfType, role)?.takeRetainedValue() as String? {
    print("Default PDF handler: \(currentHandler)")
} else {
    print("Default PDF handler set.")
}
