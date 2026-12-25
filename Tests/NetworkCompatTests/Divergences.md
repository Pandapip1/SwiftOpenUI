# Known differences from Network.framework

`ProxyConfigurationDivergenceTests.swift` is not run against Network.framework on Apple hosts: it asserts the documented behaviour where Apple's differs. It is the only reason the platforms differ; every other test in this target runs on both.

| Area | Network.framework (macOS 27.2) | Stand-in | Reason |
| --- | --- | --- | --- |
| `ProxyConfiguration.excludedDomains` and `matchDomains` | setting `excludedDomains` reads back `[]`; setting `matchDomains` reads back as both properties, also after a round trip through `URLSessionConfiguration.proxyConfigurations` | two independent properties, as documented | Apple bug; the documented behaviour is implemented |

Probe output on macOS 27.2:

```
fresh excluded [] match []
after excluded set: excluded [] match []
after match set: excluded [".example.org"] match [".example.org"]
round trip: excluded [".example.org"] match [".example.org"]
```
