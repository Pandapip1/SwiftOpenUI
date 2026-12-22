# Known differences from Security.framework

`SecKeyDivergenceTests.swift` is not run against Security.framework on macOS: it asserts the stand-in's behaviour where Apple's differs.

| Area | Security.framework | Stand-in | Reason |
| --- | --- | --- | --- |
| PSS digest algorithms with a digest longer than the hash | signs; the encoding is not reproducible from the probes (it is not RSASSA-PSS with a longer H) | `errSecParam` | Apple's scheme above the hash length is unknown, so nothing can be matched |
| PSS digest algorithms with a digest shorter than the hash | signs, with H = hash(...)[:length] and a salt as long as the hash; Apple's own verify then fails | same signatures, verify fails | reproduced from the probes |
| EC keys of 192 bits | supported | `errSecParam` | BoringSSL has no P-192 curve |
| Missing EC key size, zero-length raw signing | the process crashes | `errSecParam` | not reproducible |
| RSA PKCS#1 v1.5 decryption of a malformed ciphertext | succeeds with a deterministic pseudo-random message of pseudo-random length | succeeds the same way, but the bytes and lengths differ | Apple's derivation is not documented; the stand-in uses HMAC-SHA256 over the key and the ciphertext, in constant time |
