import Foundation
import CommonCrypto
import CryptoKit

enum Crypto {
    static func md5(_ s: String) -> String {
        let d = Insecure.MD5.hash(data: Data(s.utf8))
        return d.map { String(format: "%02x", $0) }.joined()
    }

    static func aesCBC(_ data: Data, key: String, iv: String) -> Data? {
        crypt(data, key: key, iv: iv, ecb: false)
    }

    static func aesECB(_ data: Data, key: String) -> Data? {
        crypt(data, key: key, iv: nil, ecb: true)
    }

    private static func crypt(_ data: Data, key: String, iv: String?, ecb: Bool) -> Data? {
        let keyBytes = [UInt8](key.utf8)
        let input = [UInt8](data)
        var output = [UInt8](repeating: 0, count: input.count + 32)
        var moved = 0
        let options = CCOptions(kCCOptionPKCS7Padding) | (ecb ? CCOptions(kCCOptionECBMode) : 0)
        let status: CCCryptorStatus
        if let iv = iv {
            let ivBytes = [UInt8](iv.utf8)
            status = keyBytes.withUnsafeBufferPointer { kp in
                ivBytes.withUnsafeBufferPointer { ip in
                    input.withUnsafeBufferPointer { inp in
                        output.withUnsafeMutableBufferPointer { outp in
                            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), options,
                                    kp.baseAddress, kp.count, ip.baseAddress,
                                    inp.baseAddress, inp.count, outp.baseAddress, outp.count, &moved)
                        }
                    }
                }
            }
        } else {
            status = keyBytes.withUnsafeBufferPointer { kp in
                input.withUnsafeBufferPointer { inp in
                    output.withUnsafeMutableBufferPointer { outp in
                        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), options,
                                kp.baseAddress, kp.count, nil,
                                inp.baseAddress, inp.count, outp.baseAddress, outp.count, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(output[0..<moved])
    }
}
